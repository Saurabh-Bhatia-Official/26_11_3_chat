import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import 'avatar_badge.dart';

class CallHistoryModal extends StatefulWidget {
  final Function(
    String conversationId,
    String otherId,
    String otherName,
    bool isVideo,
  )?
  onCallBack;

  const CallHistoryModal({super.key, this.onCallBack});

  @override
  State<CallHistoryModal> createState() => _CallHistoryModalState();
}

class _CallHistoryModalState extends State<CallHistoryModal> {
  bool _isLoading = true;
  List<CallSessionModel> _history = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchHistory();
  }

  Future<void> _fetchHistory() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final list = await ApiService.getCallHistory();
      if (mounted) {
        setState(() {
          _history = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load call history: $e';
          _isLoading = false;
        });
      }
    }
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '0s';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    if (m > 0) {
      return '${m}m ${s}s';
    }
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.currentUser;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final surfaceBg = isLight ? Colors.white : const Color(0xFF0F172A);
    final textPrimary = isLight ? const Color(0xFF0F172A) : Colors.white;
    final textSecondary = isLight ? const Color(0xFF475569) : Colors.white70;
    final textMuted = isLight ? const Color(0xFF64748B) : Colors.white54;
    final borderCol = isLight
        ? const Color(0xFFE2E8F0)
        : Colors.white.withOpacity(0.08);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 480,
        height: 560,
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isLight ? 0.14 : 0.6),
              blurRadius: 32,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.call_rounded,
                      color: Color(0xFF06B6D4),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Call History',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Recent 1-to-1 encrypted voice & video calls',
                          style: TextStyle(color: textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close,
                      color: textSecondary,
                      size: 20,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(color: borderCol, height: 1),

            // Content
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF06B6D4),
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              color: Color(0xFFEF4444),
                              size: 36,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 13,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: _fetchHistory,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF06B6D4),
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _history.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.phone_missed_outlined,
                            size: 48,
                            color: textMuted.withOpacity(0.45),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No call history yet',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Start an encrypted 1-to-1 audio or video call.',
                            style: TextStyle(
                              color: textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      itemCount: _history.length,
                      separatorBuilder: (_, __) =>
                          Divider(color: borderCol, height: 1),
                      itemBuilder: (context, index) {
                        final call = _history[index];
                        final isCaller = call.callerId == me.id;
                        final otherName = isCaller
                            ? call.receiverName
                            : call.callerName;
                        final otherAvatar = isCaller
                            ? call.receiverAvatarUrl
                            : call.callerAvatarUrl;
                        final isVideo = call.callType.toUpperCase() == 'VIDEO';
                        final upperStatus = call.status.toUpperCase();
                        final isMissedOrDeclined =
                            upperStatus == 'REJECTED' ||
                            upperStatus == 'MISSED' ||
                            upperStatus == 'CANCELLED' ||
                            upperStatus == 'BUSY' ||
                            upperStatus == 'FAILED';

                        IconData statusIcon;
                        Color statusColor;
                        String statusLabel;

                        if (upperStatus == 'REJECTED') {
                          statusIcon = Icons.call_end;
                          statusColor = const Color(0xFFEF4444);
                          statusLabel = isCaller ? 'Declined' : 'Declined';
                        } else if (upperStatus == 'MISSED' || upperStatus == 'BUSY') {
                          statusIcon = Icons.call_missed;
                          statusColor = const Color(0xFFEF4444);
                          statusLabel = upperStatus == 'BUSY' ? 'Busy' : 'Missed';
                        } else if (upperStatus == 'CANCELLED') {
                          statusIcon = isCaller ? Icons.call_made : Icons.call_missed;
                          statusColor = const Color(0xFFF59E0B);
                          statusLabel = 'Cancelled';
                        } else if (isCaller) {
                          statusIcon = Icons.call_made;
                          statusColor = const Color(0xFF10B981);
                          statusLabel = 'Outgoing';
                        } else {
                          statusIcon = Icons.call_received;
                          statusColor = const Color(0xFF06B6D4);
                          statusLabel = 'Incoming';
                        }

                        final dateStr = DateFormat(
                          'MMM d, h:mm a',
                        ).format(call.startedAt.toLocal());

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          leading: AvatarBadge(
                            avatarUrl: otherAvatar,
                            name: otherName,
                            radius: 20,
                          ),
                          title: Text(
                            otherName,
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(statusIcon, color: statusColor, size: 14),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$statusLabel ${isVideo ? "Video" : "Audio"}',
                                    style: TextStyle(
                                      color: statusColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '• $dateStr',
                                style: TextStyle(
                                  color: textMuted,
                                  fontSize: 11,
                                ),
                              ),
                              if (!isMissedOrDeclined && call.durationSeconds > 0)
                                Text(
                                  '• ${_formatDuration(call.durationSeconds)}',
                                  style: TextStyle(
                                    color: textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              isVideo
                                  ? Icons.videocam_outlined
                                  : Icons.phone_outlined,
                              color: const Color(0xFF06B6D4),
                              size: 20,
                            ),
                            tooltip: isVideo
                                ? 'Start Video Call'
                                : 'Start Audio Call',
                            onPressed: () {
                              Navigator.of(context).pop();
                              if (widget.onCallBack != null) {
                                final otherId = isCaller
                                    ? call.receiverId
                                    : call.callerId;
                                widget.onCallBack!(
                                  call.conversationId,
                                  otherId,
                                  otherName,
                                  isVideo,
                                );
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
