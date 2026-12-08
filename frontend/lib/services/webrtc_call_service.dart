import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../models/models.dart';
import 'api_service.dart';
import 'call_signaling_service.dart';
import 'permission_service.dart';

enum CallState {
  idle,
  calling,
  ringing,
  connecting,
  connected,
  reconnecting,
  busy,
  failed,
  ended,
}

class WebRtcCallService {
  final CallSignalingService _signaling = CallSignalingService();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  CallSessionModel? _currentSession;
  CallSessionModel? get currentSession => _currentSession;

  CallState _state = CallState.idle;
  CallState get state => _state;

  bool _isMuted = false;
  bool get isMuted => _isMuted;

  bool _isCameraOff = false;
  bool get isCameraOff => _isCameraOff;

  bool _isSpeakerOn = true;
  bool get isSpeakerOn => _isSpeakerOn;

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _remoteDescriptionSet = false;

  int _durationSeconds = 0;
  int get durationSeconds => _durationSeconds;
  Timer? _durationTimer;
  Timer? _callTimeoutTimer;
  Timer? _heartbeatTimer;
  Timer? _disconnectGraceTimer;

  StreamSubscription? _signalSubscription;

  final _stateController = StreamController<CallState>.broadcast();
  Stream<CallState> get onStateChanged => _stateController.stream;

  final _errorController = StreamController<String>.broadcast();
  Stream<String> get onError => _errorController.stream;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;
  bool get hasLocalStream => _isInitialized && _localStream != null;
  bool get hasRemoteStream => _isInitialized && _remoteStream != null;

  Future<void> initializeRenderers() async {
    if (_isInitialized) return;
    try {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _isInitialized = true;
    } catch (e) {
      debugPrint('[WebRtcCallService] Error initializing renderers: $e');
    }
  }

  void _setState(CallState newState) {
    if (_state != newState) {
      _state = newState;
      _stateController.add(newState);

      if (newState == CallState.connected) {
        _startDurationTimer();
      } else if (newState == CallState.ended ||
          newState == CallState.failed ||
          newState == CallState.busy) {
        _stopDurationTimer();
      }
    }
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationSeconds = 0;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _durationSeconds++;
      _stateController.add(_state);
    });
  }

  void _stopDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _callTimeoutTimer?.cancel();
    _callTimeoutTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _disconnectGraceTimer?.cancel();
    _disconnectGraceTimer = null;
  }

  void _startHeartbeatTimer(String callId) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_currentSession?.id == callId &&
          (_state == CallState.connecting ||
              _state == CallState.connected ||
              _state == CallState.reconnecting)) {
        ApiService.heartbeatCall(callId);
      }
    });
  }

  /// Start an outgoing call (Audio or Video)
  Future<bool> startCall({
    required String conversationId,
    required String receiverId,
    required String receiverName,
    required bool isVideo,
    CallSessionModel? existingSession,
  }) async {
    if (_currentSession != null ||
        _peerConnection != null ||
        _localStream != null) {
      cleanup();
    }
    await initializeRenderers();
    _setState(CallState.calling);

    try {
      // 1. Create or use existing CallSession in backend
      final CallSessionModel session;
      if (existingSession != null) {
        session = existingSession;
      } else {
        session = await ApiService.initiateCall(
          conversationId: conversationId,
          receiverId: receiverId,
          receiverName: receiverName,
          callType: isVideo ? 'VIDEO' : 'AUDIO',
        );
      }

      _currentSession = session;

      if (session.status == 'BUSY') {
        _setState(CallState.busy);
        _currentSession = null;
        return false;
      }

      _setState(CallState.ringing);
      _startHeartbeatTimer(session.id);

      // Start 45s timeout for unanswered call
      _callTimeoutTimer?.cancel();
      _callTimeoutTimer = Timer(const Duration(seconds: 45), () {
        if (_state == CallState.calling || _state == CallState.ringing) {
          handleTimeout();
        }
      });

      // 2. Acquire local media with proactive permission checks
      await _getUserMedia(isVideo);

      // Set default audio routing: speakerphone for video calls, earpiece for voice calls
      _isSpeakerOn = isVideo;
      try {
        Helper.setSpeakerphoneOn(_isSpeakerOn);
      } catch (_) {}

      // 3. Create PeerConnection with coturn STUN/TURN servers
      await _createPeerConnection();

      // 4. Create and send SDP Offer
      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': isVideo ? 1 : 0,
      });
      await _peerConnection!.setLocalDescription(offer);

      _listenToSignaling();

      _signaling.sendSignal({
        'type': 'WEBRTC_OFFER',
        'callId': session.id,
        'conversationId': conversationId,
        'targetUserId': receiverId,
        'senderId': ApiService.currentUser.id,
        'sdp': offer.sdp,
        'sdpType': offer.type,
      });

      return true;
    } catch (e) {
      debugPrint('[WebRtcCallService] startCall failed: $e');
      if (_currentSession != null) {
        try {
          await ApiService.cancelCall(_currentSession!.id);
        } catch (_) {}
      }
      _errorController.add('Could not initiate call: $e');
      _setState(CallState.failed);
      cleanup();
      return false;
    }
  }

  /// Accept an incoming call
  Future<bool> answerCall(CallSessionModel session) async {
    if (_currentSession != null ||
        _peerConnection != null ||
        _localStream != null) {
      cleanup();
    }
    await initializeRenderers();
    _currentSession = session;
    _setState(CallState.connecting);
    _startHeartbeatTimer(session.id);

    try {
      await ApiService.acceptCall(session.id);

      final isVideo = session.callType.toUpperCase() == 'VIDEO';

      // 1. Acquire local media with proactive permission checks
      await _getUserMedia(isVideo);

      // Set default audio routing
      _isSpeakerOn = isVideo;
      try {
        Helper.setSpeakerphoneOn(_isSpeakerOn);
      } catch (_) {}

      // 2. Create PeerConnection
      await _createPeerConnection();

      _listenToSignaling();

      // Notify caller that we accepted and are ready for media negotiation
      _signaling.sendSignal({
        'type': 'CALL_ACCEPT',
        'callId': session.id,
        'conversationId': session.conversationId,
        'targetUserId': session.callerId,
        'senderId': ApiService.currentUser.id,
      });

      return true;
    } catch (e) {
      debugPrint('[WebRtcCallService] answerCall failed: $e');
      try {
        await ApiService.endCall(session.id, durationSeconds: 0);
      } catch (_) {}
      _errorController.add('Failed to answer call: $e');
      _setState(CallState.failed);
      cleanup();
      return false;
    }
  }

  /// Reject incoming call
  Future<void> rejectCall(String callId) async {
    try {
      await ApiService.rejectCall(callId);
      if (_currentSession != null) {
        _signaling.sendSignal({
          'type': 'CALL_REJECT',
          'callId': callId,
          'targetUserId': _currentSession!.callerId,
          'senderId': ApiService.currentUser.id,
        });
      }
    } catch (_) {}
    _setState(CallState.ended);
    cleanup();
  }

  /// Cancel outgoing call before answer
  Future<void> cancelCall() async {
    if (_currentSession != null) {
      try {
        await ApiService.cancelCall(_currentSession!.id);
        _signaling.sendSignal({
          'type': 'CALL_CANCEL',
          'callId': _currentSession!.id,
          'targetUserId': _currentSession!.receiverId,
          'senderId': ApiService.currentUser.id,
        });
      } catch (_) {}
    }
    _setState(CallState.ended);
    cleanup();
  }

  /// Unanswered call timeout
  Future<void> handleTimeout() async {
    if (_currentSession != null) {
      try {
        await ApiService.timeoutCall(_currentSession!.id);
        _signaling.sendSignal({
          'type': 'CALL_TIMEOUT',
          'callId': _currentSession!.id,
          'targetUserId': _currentSession!.receiverId,
          'senderId': ApiService.currentUser.id,
        });
      } catch (_) {}
    }
    _setState(CallState.failed);
    cleanup();
  }

  /// End an active call
  Future<void> endCall() async {
    final session = _currentSession;
    if (session != null &&
        session.callerId == ApiService.currentUser.id &&
        (_state == CallState.calling || _state == CallState.ringing)) {
      await cancelCall();
      return;
    }
    try {
      if (session != null) {
        await ApiService.endCall(
          session.id,
          durationSeconds: _durationSeconds,
        );
        final targetId = (session.callerId == ApiService.currentUser.id)
            ? session.receiverId
            : session.callerId;

        _signaling.sendSignal({
          'type': 'CALL_END',
          'callId': session.id,
          'targetUserId': targetId,
          'senderId': ApiService.currentUser.id,
        });
      }
    } catch (_) {
    } finally {
      _setState(CallState.ended);
      cleanup();
    }
  }

  Future<void> _getUserMedia(bool isVideo) async {
    // 1. Proactively request microphone permission
    final micGranted = await PermissionService.requestPermission(
      null,
      AppPermissionType.microphone,
      showRationale: false,
    );
    if (!micGranted) {
      throw Exception('Microphone permission required for calling');
    }

    // 2. If video, check camera permission
    bool enableVideo = isVideo;
    if (isVideo) {
      final camGranted = await PermissionService.requestPermission(
        null,
        AppPermissionType.camera,
        showRationale: false,
      );
      if (!camGranted) {
        debugPrint(
          '[WebRtcCallService] Camera permission denied, falling back to audio only',
        );
        enableVideo = false;
        _errorController.add(
          'Camera permission denied; voice-only mode enabled.',
        );
      }
    }

    final Map<String, dynamic> mediaConstraints = {
      'audio': true,
      'video': enableVideo
          ? {
              'mandatory': {
                'minWidth': '640',
                'minHeight': '480',
                'minFrameRate': '30',
              },
              'facingMode': 'user',
              'optional': [],
            }
          : false,
    };

    try {
      _localStream = await navigator.mediaDevices.getUserMedia(
        mediaConstraints,
      );
      localRenderer.srcObject = _localStream;
    } catch (e) {
      debugPrint('[WebRtcCallService] Error obtaining user media: $e');
      // If video fails due to no camera, try audio only
      if (enableVideo) {
        try {
          _localStream = await navigator.mediaDevices.getUserMedia({
            'audio': true,
            'video': false,
          });
          localRenderer.srcObject = _localStream;
        } catch (audioErr) {
          throw Exception(
            'Microphone permission required or hardware unavailable',
          );
        }
      } else {
        throw Exception(
          'Microphone permission required or hardware unavailable',
        );
      }
    }
  }

  Future<void> _handleRemoteCandidate(Map<String, dynamic> candMap) async {
    final candidate = RTCIceCandidate(
      candMap['candidate'],
      candMap['sdpMid'],
      candMap['sdpMLineIndex'],
    );
    if (_peerConnection != null && _remoteDescriptionSet) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (e) {
        debugPrint('[WebRtcCallService] addCandidate error: $e');
      }
    } else {
      _pendingRemoteCandidates.add(candidate);
    }
  }

  Future<void> _drainPendingCandidates() async {
    _remoteDescriptionSet = true;
    if (_peerConnection != null && _pendingRemoteCandidates.isNotEmpty) {
      for (final candidate in _pendingRemoteCandidates) {
        try {
          await _peerConnection!.addCandidate(candidate);
        } catch (e) {
          debugPrint('[WebRtcCallService] drainCandidate error: $e');
        }
      }
      _pendingRemoteCandidates.clear();
    }
  }

  Future<void> _createPeerConnection() async {
    final iceServers = await ApiService.getIceServers();

    final Map<String, dynamic> configuration = {
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    };

    final Map<String, dynamic> loopbackConstraints = {
      'mandatory': {},
      'optional': [
        {'DtlsSrtpKeyAgreement': true},
      ],
    };

    _peerConnection = await createPeerConnection(
      configuration,
      loopbackConstraints,
    );

    // Add local tracks to peer connection
    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    // Handle remote track
    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams[0];
        remoteRenderer.srcObject = _remoteStream;
        _setState(CallState.connected);
      }
    };

    // Handle ICE candidates
    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (_currentSession != null) {
        final targetId =
            (_currentSession!.callerId == ApiService.currentUser.id)
            ? _currentSession!.receiverId
            : _currentSession!.callerId;

        _signaling.sendSignal({
          'type': 'ICE_CANDIDATE',
          'callId': _currentSession!.id,
          'targetUserId': targetId,
          'candidate': candidate.toMap(),
        });
      }
    };

    // Handle connection state changes
    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      debugPrint('[WebRtcCallService] ConnectionState: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _disconnectGraceTimer?.cancel();
        _disconnectGraceTimer = null;
        _setState(CallState.connected);
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _setState(CallState.reconnecting);
        _disconnectGraceTimer?.cancel();
        _disconnectGraceTimer = Timer(const Duration(seconds: 10), () {
          if (_state == CallState.reconnecting) {
            endCall();
          }
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _setState(CallState.failed);
        endCall();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _setState(CallState.ended);
        cleanup();
      }
    };
  }

  void _listenToSignaling() {
    _signalSubscription?.cancel();
    _signalSubscription = _signaling.onSignal.listen((signal) async {
      final type = signal['type'] as String?;
      final callId = signal['callId'] as String?;

      if (_currentSession != null &&
          callId != null &&
          callId != _currentSession!.id) {
        return; // Ignore signals for other calls
      }

      switch (type) {
        case 'CALL_ACCEPT':
          _setState(CallState.connecting);
          // If we are the caller, immediately re-send our SDP offer so the receiver is guaranteed to receive it
          if (_peerConnection != null) {
            try {
              final localDesc = await _peerConnection!.getLocalDescription();
              if (localDesc != null) {
                final targetId =
                    (_currentSession?.callerId == ApiService.currentUser.id)
                    ? _currentSession?.receiverId
                    : _currentSession?.callerId;
                if (targetId != null) {
                  _signaling.sendSignal({
                    'type': 'WEBRTC_OFFER',
                    'callId': _currentSession?.id,
                    'conversationId': _currentSession?.conversationId,
                    'targetUserId': targetId,
                    'senderId': ApiService.currentUser.id,
                    'sdp': localDesc.sdp,
                    'sdpType': localDesc.type,
                  });
                }
              }
            } catch (e) {
              debugPrint(
                '[WebRtcCallService] Error transmitting offer on CALL_ACCEPT: $e',
              );
            }
          }
          break;

        case 'CALL_REJECT':
          _setState(CallState.ended);
          _errorController.add('Call was rejected');
          cleanup();
          break;

        case 'CALL_CANCEL':
          _setState(CallState.ended);
          cleanup();
          break;

        case 'CALL_END':
          _setState(CallState.ended);
          cleanup();
          break;

        case 'CALL_BUSY':
          _setState(CallState.busy);
          _errorController.add('Recipient is busy on another call');
          break;

        case 'CALL_TIMEOUT':
          _setState(CallState.failed);
          _errorController.add('Call was not answered');
          cleanup();
          break;

        case 'WEBRTC_OFFER':
          if (_peerConnection != null) {
            final sdp = signal['sdp'] as String?;
            if (sdp != null) {
              await _peerConnection!.setRemoteDescription(
                RTCSessionDescription(sdp, 'offer'),
              );
              await _drainPendingCandidates();
              final answer = await _peerConnection!.createAnswer({
                'offerToReceiveAudio': 1,
                'offerToReceiveVideo': (_currentSession?.callType == 'VIDEO')
                    ? 1
                    : 0,
              });
              await _peerConnection!.setLocalDescription(answer);

              final targetId =
                  signal['senderId'] as String? ?? _currentSession?.callerId;
              if (targetId != null) {
                _signaling.sendSignal({
                  'type': 'WEBRTC_ANSWER',
                  'callId': _currentSession?.id,
                  'targetUserId': targetId,
                  'senderId': ApiService.currentUser.id,
                  'sdp': answer.sdp,
                  'sdpType': answer.type,
                });
              }
            }
          }
          break;

        case 'WEBRTC_ANSWER':
          if (_peerConnection != null) {
            final sdp = signal['sdp'] as String?;
            if (sdp != null) {
              await _peerConnection!.setRemoteDescription(
                RTCSessionDescription(sdp, 'answer'),
              );
              await _drainPendingCandidates();
              _setState(CallState.connected);
            }
          }
          break;

        case 'ICE_CANDIDATE':
          final candMap = signal['candidate'] as Map<String, dynamic>?;
          if (candMap != null) {
            await _handleRemoteCandidate(candMap);
          }
          break;
      }
    });
  }

  void toggleMicrophone() {
    _isMuted = !_isMuted;
    if (_localStream != null) {
      final audioTracks = _localStream!.getAudioTracks();
      for (final track in audioTracks) {
        track.enabled = !_isMuted;
      }
    }
    _stateController.add(_state);
  }

  void toggleCamera() {
    _isCameraOff = !_isCameraOff;
    if (_localStream != null) {
      final videoTracks = _localStream!.getVideoTracks();
      for (final track in videoTracks) {
        track.enabled = !_isCameraOff;
      }
    }
    _stateController.add(_state);
  }

  Future<void> switchCamera() async {
    if (_localStream != null) {
      final videoTracks = _localStream!.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        try {
          await Helper.switchCamera(videoTracks[0]);
        } catch (e) {
          debugPrint('[WebRtcCallService] Switch camera error: $e');
        }
      }
    }
  }

  void toggleSpeakerphone() {
    _isSpeakerOn = !_isSpeakerOn;
    if (_localStream != null) {
      try {
        Helper.setSpeakerphoneOn(_isSpeakerOn);
      } catch (_) {}
    }
    _stateController.add(_state);
  }

  void cleanup() {
    _stopDurationTimer();
    _signalSubscription?.cancel();
    _signalSubscription = null;

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        track.stop();
      }
      _localStream!.dispose();
      _localStream = null;
    }

    if (_remoteStream != null) {
      for (final track in _remoteStream!.getTracks()) {
        track.stop();
      }
      _remoteStream!.dispose();
      _remoteStream = null;
    }

    if (_isInitialized) {
      try {
        localRenderer.srcObject = null;
        remoteRenderer.srcObject = null;
      } catch (_) {}
    }

    _peerConnection?.close();
    _peerConnection?.dispose();
    _peerConnection = null;

    _remoteDescriptionSet = false;
    _pendingRemoteCandidates.clear();

    _isMuted = false;
    _isCameraOff = false;
    _isSpeakerOn = true;
    _currentSession = null;
    _state = CallState.idle;
  }

  void dispose() {
    cleanup();
    if (_isInitialized) {
      try {
        localRenderer.dispose();
        remoteRenderer.dispose();
      } catch (_) {}
      _isInitialized = false;
    }
    _stateController.close();
    _errorController.close();
  }
}
