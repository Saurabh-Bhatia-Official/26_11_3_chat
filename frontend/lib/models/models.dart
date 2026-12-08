import 'package:flutter/material.dart';

class UserModel {
  final String id;
  final String username;
  final String displayName;
  final String? email;
  final String? phone;
  final String? avatarUrl;
  final String bio;
  final String statusMessage;
  final int safetyScore;
  final bool isVerified;
  final bool isAdmin;
  final bool isOnline;
  final bool isPrivate;
  final DateTime? lastSeen;
  final String appIconPreference;
  final String themePreference;
  final String? softwareName;
  final String? customLogoUrl;

  UserModel({
    required this.id,
    required this.username,
    required this.displayName,
    this.email,
    this.phone,
    this.avatarUrl,
    this.bio = '',
    this.statusMessage = 'Available',
    this.safetyScore = 100,
    this.isVerified = false,
    this.isAdmin = false,
    this.isOnline = true,
    this.isPrivate = false,
    this.lastSeen,
    this.appIconPreference = 'whisper',
    this.themePreference = 'minimalLight',
    this.softwareName,
    this.customLogoUrl,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final lastSeenDt = json['lastSeen'] != null
        ? DateTime.tryParse(json['lastSeen'].toString())
        : null;
    final recentlyActive = lastSeenDt != null &&
        DateTime.now().toUtc().difference(lastSeenDt.toUtc()).inMinutes < 5;

    return UserModel(
      id: json['id']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      displayName:
          json['displayName']?.toString() ??
          json['username']?.toString() ??
          'User',
      email: json['email']?.toString(),
      phone: json['phone']?.toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      bio: json['bio']?.toString() ?? '',
      statusMessage: json['statusMessage']?.toString() ?? 'Available',
      safetyScore: (json['safetyScore'] as num?)?.toInt() ?? 100,
      isVerified: json['isVerified'] == true,
      isAdmin: json['isAdmin'] == true,
      isOnline: json['isOnline'] as bool? ?? recentlyActive,
      isPrivate:
          json['isPrivate'] == true ||
          json['private'] == true ||
          json['is_private'] == true ||
          json['isPrivate']?.toString() == 'true' ||
          json['private']?.toString() == 'true' ||
          json['is_private']?.toString() == '1' ||
          json['isPrivate'] == 1,
      lastSeen: lastSeenDt,
      appIconPreference: json['appIconPreference']?.toString() ?? 'whisper',
      themePreference: json['themePreference']?.toString() ?? 'minimalLight',
      softwareName: json['softwareName']?.toString(),
      customLogoUrl: json['customLogoUrl']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'displayName': displayName,
    'email': email,
    'phone': phone,
    'avatarUrl': avatarUrl,
    'bio': bio,
    'statusMessage': statusMessage,
    'safetyScore': safetyScore,
    'isVerified': isVerified,
    'isAdmin': isAdmin,
    'isOnline': isOnline,
    'isPrivate': isPrivate,
    'private': isPrivate,
    if (lastSeen != null) 'lastSeen': lastSeen!.toIso8601String(),
    'appIconPreference': appIconPreference,
    'themePreference': themePreference,
    'softwareName': softwareName,
    'customLogoUrl': customLogoUrl,
  };

  UserModel copyWith({
    String? id,
    String? username,
    String? displayName,
    String? email,
    String? phone,
    String? avatarUrl,
    String? bio,
    String? statusMessage,
    int? safetyScore,
    bool? isVerified,
    bool? isAdmin,
    bool? isOnline,
    bool? isPrivate,
    DateTime? lastSeen,
    String? appIconPreference,
    String? themePreference,
    String? softwareName,
    String? customLogoUrl,
  }) {
    return UserModel(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      statusMessage: statusMessage ?? this.statusMessage,
      safetyScore: safetyScore ?? this.safetyScore,
      isVerified: isVerified ?? this.isVerified,
      isAdmin: isAdmin ?? this.isAdmin,
      isOnline: isOnline ?? this.isOnline,
      isPrivate: isPrivate ?? this.isPrivate,
      lastSeen: lastSeen ?? this.lastSeen,
      appIconPreference: appIconPreference ?? this.appIconPreference,
      themePreference: themePreference ?? this.themePreference,
      softwareName: softwareName ?? this.softwareName,
      customLogoUrl: customLogoUrl ?? this.customLogoUrl,
    );
  }
}

class ConversationModel {
  final String id;
  final String title;
  final String? description;
  final bool isGroup;
  final String? avatarUrl;
  final String? createdBy;
  final String? participant1Id;
  final String? participant1Name;
  final String? participant1Avatar;
  final String? participant2Id;
  final String? participant2Name;
  final String? participant2Avatar;
  final List<String> groupAdminIds;
  final List<String> participantIds;
  final String? lastMessagePreview;
  final DateTime lastMessageAt;
  final int unreadCount;
  final bool isPinned;
  final bool isMuted;
  final bool isArchived;
  final String? pinnedMessageId;
  final String wallpaperType;
  final String? wallpaperValue;
  final String? chatAccentColor;

  ConversationModel({
    required this.id,
    required this.title,
    this.description,
    this.isGroup = false,
    this.avatarUrl,
    this.createdBy,
    this.participant1Id,
    this.participant1Name,
    this.participant1Avatar,
    this.participant2Id,
    this.participant2Name,
    this.participant2Avatar,
    this.groupAdminIds = const [],
    this.participantIds = const [],
    this.lastMessagePreview,
    required this.lastMessageAt,
    this.unreadCount = 0,
    this.isPinned = false,
    this.isMuted = false,
    this.isArchived = false,
    this.pinnedMessageId,
    this.wallpaperType = 'DEFAULT',
    this.wallpaperValue,
    this.chatAccentColor,
  });

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    List<String> parseStringList(dynamic val) {
      if (val == null) return [];
      if (val is List) return val.map((e) => e.toString()).toList();
      if (val is String && val.isNotEmpty) {
        return val
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      return [];
    }

    return ConversationModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Chat',
      description: json['description']?.toString(),
      isGroup: json['isGroup'] == true,
      avatarUrl: json['avatarUrl']?.toString(),
      createdBy: json['createdBy']?.toString(),
      participant1Id: json['participant1Id']?.toString(),
      participant1Name: json['participant1Name']?.toString(),
      participant1Avatar: json['participant1Avatar']?.toString(),
      participant2Id: json['participant2Id']?.toString(),
      participant2Name: json['participant2Name']?.toString(),
      participant2Avatar: json['participant2Avatar']?.toString(),
      groupAdminIds: parseStringList(json['groupAdminIds']),
      participantIds: parseStringList(json['participantIds']),
      lastMessagePreview: json['lastMessagePreview']?.toString(),
      lastMessageAt: json['lastMessageAt'] != null
          ? DateTime.tryParse(json['lastMessageAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      isPinned: json['isPinned'] == true || json['pinned'] == true,
      isMuted: json['isMuted'] == true || json['muted'] == true,
      isArchived: json['isArchived'] == true || json['archived'] == true,
      pinnedMessageId: json['pinnedMessageId']?.toString(),
      wallpaperType: json['wallpaperType']?.toString() ?? 'DEFAULT',
      wallpaperValue: json['wallpaperValue']?.toString(),
      chatAccentColor: json['chatAccentColor']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'isGroup': isGroup,
    'avatarUrl': avatarUrl,
    'createdBy': createdBy,
    'participant1Id': participant1Id,
    'participant1Name': participant1Name,
    'participant1Avatar': participant1Avatar,
    'participant2Id': participant2Id,
    'participant2Name': participant2Name,
    'participant2Avatar': participant2Avatar,
    'groupAdminIds': groupAdminIds,
    'participantIds': participantIds,
    'lastMessagePreview': lastMessagePreview,
    'lastMessageAt': lastMessageAt.toIso8601String(),
    'unreadCount': unreadCount,
    'isPinned': isPinned,
    'isMuted': isMuted,
    'isArchived': isArchived,
    'pinnedMessageId': pinnedMessageId,
    'wallpaperType': wallpaperType,
    'wallpaperValue': wallpaperValue,
    'chatAccentColor': chatAccentColor,
  };

  ConversationModel copyWith({
    String? title,
    String? description,
    String? avatarUrl,
    String? lastMessagePreview,
    DateTime? lastMessageAt,
    int? unreadCount,
    bool? isPinned,
    bool? isMuted,
    bool? isArchived,
    String? pinnedMessageId,
    String? wallpaperType,
    String? wallpaperValue,
    String? chatAccentColor,
    bool clearWallpaperValue = false,
    bool clearChatAccentColor = false,
    bool clearPinnedMessageId = false,
  }) {
    return ConversationModel(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      isGroup: isGroup,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdBy: createdBy,
      participant1Id: participant1Id,
      participant1Name: participant1Name,
      participant1Avatar: participant1Avatar,
      participant2Id: participant2Id,
      participant2Name: participant2Name,
      participant2Avatar: participant2Avatar,
      groupAdminIds: groupAdminIds,
      participantIds: participantIds,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCount: unreadCount ?? this.unreadCount,
      isPinned: isPinned ?? this.isPinned,
      isMuted: isMuted ?? this.isMuted,
      isArchived: isArchived ?? this.isArchived,
      pinnedMessageId: clearPinnedMessageId
          ? null
          : (pinnedMessageId ?? this.pinnedMessageId),
      wallpaperType: wallpaperType ?? this.wallpaperType,
      wallpaperValue: clearWallpaperValue
          ? null
          : (wallpaperValue ?? this.wallpaperValue),
      chatAccentColor: clearChatAccentColor
          ? null
          : (chatAccentColor ?? this.chatAccentColor),
    );
  }

  bool isAdmin(String userId) {
    return groupAdminIds.contains(userId) || createdBy == userId;
  }

  String getTitleForUser(UserModel me) {
    if (isGroup) return title;
    if (participant1Id != null && participant2Id != null) {
      if (me.id == participant1Id &&
          participant2Name != null &&
          participant2Name!.isNotEmpty) {
        return participant2Name!;
      }
      if (me.id == participant2Id &&
          participant1Name != null &&
          participant1Name!.isNotEmpty) {
        return participant1Name!;
      }
    }
    final myName = me.displayName.toLowerCase().trim();
    final myUser = me.username.toLowerCase().trim();
    final t = title.toLowerCase().trim();
    if (t == myName || t == myUser) {
      if (participant1Name != null &&
          participant1Name!.isNotEmpty &&
          participant1Name!.toLowerCase().trim() != myName) {
        return participant1Name!;
      }
      if (participant2Name != null &&
          participant2Name!.isNotEmpty &&
          participant2Name!.toLowerCase().trim() != myName) {
        return participant2Name!;
      }
    }
    return title;
  }

  String? getAvatarForUser(UserModel me) {
    if (isGroup) return avatarUrl;
    if (participant1Id != null && participant2Id != null) {
      if (me.id == participant1Id &&
          participant2Avatar != null &&
          participant2Avatar!.isNotEmpty) {
        return participant2Avatar;
      }
      if (me.id == participant2Id &&
          participant1Avatar != null &&
          participant1Avatar!.isNotEmpty) {
        return participant1Avatar;
      }
    }
    return avatarUrl;
  }

  String getOtherUsername(UserModel me, [Map<String, UserModel>? userCache]) {
    if (isGroup) return '';
    final otherId = (me.id == participant1Id)
        ? participant2Id
        : (me.id == participant2Id ? participant1Id : null);
    if (otherId != null &&
        userCache != null &&
        userCache.containsKey(otherId)) {
      return userCache[otherId]!.username;
    }
    final otherName = getTitleForUser(me);
    if (userCache != null) {
      for (final u in userCache.values) {
        if (u.id == otherId ||
            u.displayName.toLowerCase() == otherName.toLowerCase() ||
            u.username.toLowerCase() == otherName.toLowerCase()) {
          return u.username;
        }
      }
    }
    return otherName.toLowerCase().replaceAll(' ', '_').replaceAll('@', '');
  }
}

enum MessageType { text, image, audio, video, file, system }

class MessageModel {
  final String id;
  final String conversationId;
  final String senderId;
  final String senderName;
  final String? senderAvatarUrl;
  final String content;
  final MessageType type;
  final String? mediaUrl;
  final String? mediaPublicId;
  final int? mediaBytes;
  final String? fileId;
  final String? replyToId;
  final bool safetyFlagged;
  final String deliveryStatus;
  final bool isDeleted;
  final bool isEdited;
  final DateTime? editedAt;
  final List<String> deletedForUserIds;
  final bool isPinned;
  final DateTime? pinnedAt;
  final String? pinnedById;
  final DateTime createdAt;
  final Map<String, int> reactions; // emoji -> count
  final Map<String, List<String>> reactionUsers; // emoji -> userIds
  final bool isForwarded;
  final String? forwardedFromName;
  final List<String> readByUserIds;
  final List<String> deliveredToUserIds;
  final String? clientRequestId;
  final String syncStatus; // SYNCED, PENDING, FAILED

  MessageModel({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderName,
    this.senderAvatarUrl,
    required this.content,
    this.type = MessageType.text,
    this.mediaUrl,
    this.mediaPublicId,
    this.mediaBytes,
    this.fileId,
    this.replyToId,
    this.safetyFlagged = false,
    this.deliveryStatus = 'DELIVERED',
    this.isDeleted = false,
    this.isEdited = false,
    this.editedAt,
    this.deletedForUserIds = const [],
    this.isPinned = false,
    this.pinnedAt,
    this.pinnedById,
    required this.createdAt,
    this.reactions = const {},
    this.reactionUsers = const {},
    this.isForwarded = false,
    this.forwardedFromName,
    this.readByUserIds = const [],
    this.deliveredToUserIds = const [],
    this.clientRequestId,
    this.syncStatus = 'SYNCED',
  });

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    MessageType parseType(String? t) {
      switch (t?.toUpperCase()) {
        case 'IMAGE':
          return MessageType.image;
        case 'AUDIO':
          return MessageType.audio;
        case 'VIDEO':
          return MessageType.video;
        case 'FILE':
          return MessageType.file;
        case 'SYSTEM':
          return MessageType.system;
        default:
          return MessageType.text;
      }
    }

    List<String> parseStringList(dynamic val) {
      if (val == null) return [];
      if (val is List) return val.map((e) => e.toString()).toList();
      if (val is String && val.isNotEmpty) {
        return val
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      return [];
    }

    Map<String, int> parseReactions(dynamic countsJson, dynamic listJson) {
      final result = <String, int>{};
      if (countsJson is Map) {
        countsJson.forEach((k, v) {
          final count = (v is num) ? v.toInt() : int.tryParse(v.toString()) ?? 0;
          if (count > 0) result[k.toString()] = count;
        });
      } else if (listJson is List) {
        for (final item in listJson) {
          if (item is Map && item['emoji'] != null) {
            final count = (item['count'] as num?)?.toInt() ?? 1;
            if (count > 0) result[item['emoji'].toString()] = count;
          }
        }
      }
      return result;
    }

    Map<String, List<String>> parseReactionUsers(dynamic listJson) {
      final result = <String, List<String>>{};
      if (listJson is List) {
        for (final item in listJson) {
          if (item is Map && item['emoji'] != null) {
            final emoji = item['emoji'].toString();
            final rawUsers = item['userIds'];
            if (rawUsers is List) {
              result[emoji] = rawUsers.map((u) => u.toString()).toList();
            }
          }
        }
      } else if (listJson is Map) {
        listJson.forEach((k, v) {
          if (v is List) {
            result[k.toString()] = v.map((u) => u.toString()).toList();
          }
        });
      }
      return result;
    }

    return MessageModel(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? 'Member',
      senderAvatarUrl: json['senderAvatarUrl']?.toString(),
      content: json['content']?.toString() ?? '',
      type: parseType(json['type']?.toString()),
      mediaUrl: json['mediaUrl']?.toString(),
      mediaPublicId: json['mediaPublicId']?.toString(),
      mediaBytes: (json['mediaBytes'] as num?)?.toInt(),
      fileId: json['fileId']?.toString(),
      replyToId: json['replyToId']?.toString(),
      safetyFlagged: json['safetyFlagged'] == true,
      deliveryStatus: json['deliveryStatus']?.toString() ?? 'DELIVERED',
      isDeleted: json['isDeleted'] == true,
      isEdited: json['isEdited'] == true,
      editedAt: json['editedAt'] != null
          ? DateTime.tryParse(json['editedAt'].toString())
          : null,
      deletedForUserIds: parseStringList(json['deletedForUserIds']),
      isPinned: json['isPinned'] == true || json['pinned'] == true,
      pinnedAt: json['pinnedAt'] != null
          ? DateTime.tryParse(json['pinnedAt'].toString())
          : null,
      pinnedById: json['pinnedById']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      reactions: parseReactions(json['reactionCounts'], json['reactions']),
      reactionUsers: parseReactionUsers(json['reactions'] ?? json['reactionUsers']),
      isForwarded: json['isForwarded'] == true,
      forwardedFromName: json['forwardedFromName']?.toString(),
      readByUserIds: parseStringList(json['readByUserIds']),
      deliveredToUserIds: parseStringList(json['deliveredToUserIds']),
      clientRequestId: json['clientRequestId']?.toString(),
      syncStatus: json['syncStatus']?.toString() ?? 'SYNCED',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'conversationId': conversationId,
    'senderId': senderId,
    'senderName': senderName,
    'senderAvatarUrl': senderAvatarUrl,
    'content': content,
    'type': type.name.toUpperCase(),
    'mediaUrl': mediaUrl,
    'mediaPublicId': mediaPublicId,
    'mediaBytes': mediaBytes,
    'fileId': fileId,
    'replyToId': replyToId,
    'safetyFlagged': safetyFlagged,
    'deliveryStatus': deliveryStatus,
    'isDeleted': isDeleted,
    'isEdited': isEdited,
    if (editedAt != null) 'editedAt': editedAt!.toIso8601String(),
    'deletedForUserIds': deletedForUserIds,
    'isPinned': isPinned,
    if (pinnedAt != null) 'pinnedAt': pinnedAt!.toIso8601String(),
    'pinnedById': pinnedById,
    'createdAt': createdAt.toIso8601String(),
    'reactionCounts': reactions,
    'reactionUsers': reactionUsers,
    'isForwarded': isForwarded,
    'forwardedFromName': forwardedFromName,
    'readByUserIds': readByUserIds,
    'deliveredToUserIds': deliveredToUserIds,
    'clientRequestId': clientRequestId,
    'syncStatus': syncStatus,
  };

  bool hasUserReacted(String userId, String emoji) {
    final users = reactionUsers[emoji];
    return users != null && users.contains(userId);
  }

  String? getUserReaction(String userId) {
    for (final entry in reactionUsers.entries) {
      if (entry.value.contains(userId)) return entry.key;
    }
    return null;
  }

  bool canEdit(String currentUserId) {
    if (senderId != currentUserId) return false;
    if (isDeleted) return false;
    final diff = DateTime.now().difference(createdAt);
    return diff.inSeconds <= 300;
  }

  bool isDeletedForMe(String currentUserId) {
    return deletedForUserIds.contains(currentUserId);
  }
}

class FileMetadataModel {
  final String id;
  final String? conversationId;
  final String? messageId;
  final String uploaderId;
  final String uploaderName;
  final String originalFilename;
  final String displayName;
  final String contentType;
  final String fileExtension;
  final String fileCategory;
  final int fileSize;
  final String url;
  final String downloadUrl;
  final String previewUrl;
  final String? publicId;
  final String? resourceType;
  final DateTime createdAt;
  final DateTime updatedAt;

  FileMetadataModel({
    required this.id,
    this.conversationId,
    this.messageId,
    required this.uploaderId,
    required this.uploaderName,
    required this.originalFilename,
    required this.displayName,
    required this.contentType,
    required this.fileExtension,
    required this.fileCategory,
    required this.fileSize,
    required this.url,
    required this.downloadUrl,
    required this.previewUrl,
    this.publicId,
    this.resourceType,
    required this.createdAt,
    required this.updatedAt,
  });

  factory FileMetadataModel.fromJson(Map<String, dynamic> json) {
    final name =
        json['displayName']?.toString() ??
        json['originalFilename']?.toString() ??
        'file';
    final ext = json['fileExtension']?.toString() ??
        (name.contains('.') ? name.split('.').last.toLowerCase() : '');
    return FileMetadataModel(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString(),
      messageId: json['messageId']?.toString(),
      uploaderId: json['uploaderId']?.toString() ?? '',
      uploaderName: json['uploaderName']?.toString() ?? 'Member',
      originalFilename: json['originalFilename']?.toString() ?? name,
      displayName: name,
      contentType:
          json['contentType']?.toString() ?? 'application/octet-stream',
      fileExtension: ext,
      fileCategory: json['fileCategory']?.toString() ?? 'OTHER',
      fileSize:
          (json['fileSize'] as num?)?.toInt() ??
          (json['bytes'] as num?)?.toInt() ??
          0,
      url: json['url']?.toString() ?? '',
      downloadUrl: json['downloadUrl']?.toString() ?? '',
      previewUrl: json['previewUrl']?.toString() ?? '',
      publicId: json['public_id']?.toString() ?? json['publicId']?.toString(),
      resourceType:
          json['resource_type']?.toString() ?? json['resourceType']?.toString(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  String get formattedSize {
    if (fileSize <= 0) return '0 B';
    if (fileSize < 1024) return '$fileSize B';
    final kb = fileSize / 1024.0;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024.0).toStringAsFixed(1)} MB';
  }
}

class SafetyEventModel {
  final String id;
  final String eventType;
  final String severity; // LOW, MEDIUM, HIGH, CRITICAL
  final String description;
  final String? ipAddress;
  final DateTime createdAt;

  SafetyEventModel({
    required this.id,
    required this.eventType,
    required this.severity,
    required this.description,
    this.ipAddress,
    required this.createdAt,
  });

  factory SafetyEventModel.fromJson(Map<String, dynamic> json) {
    return SafetyEventModel(
      id: json['id'] ?? '',
      eventType: json['eventType'] ?? 'SECURITY_ALERT',
      severity: json['severity'] ?? 'LOW',
      description: json['description'] ?? '',
      ipAddress: json['ipAddress'],
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Color getSeverityColor() {
    switch (severity.toUpperCase()) {
      case 'CRITICAL':
        return const Color(0xFFEF4444);
      case 'HIGH':
        return const Color(0xFFF97316);
      case 'MEDIUM':
        return const Color(0xFFFBBF24);
      case 'LOW':
      default:
        return const Color(0xFF10B981);
    }
  }
}

class EmergencyContactModel {
  final String id;
  final String name;
  final String accountOrEmail;
  final String relationship;
  final String? phone;
  final bool notifyOnAlert;
  final DateTime createdAt;

  EmergencyContactModel({
    required this.id,
    required this.name,
    required this.accountOrEmail,
    required this.relationship,
    this.phone,
    this.notifyOnAlert = true,
    required this.createdAt,
  });

  factory EmergencyContactModel.fromJson(Map<String, dynamic> json) {
    return EmergencyContactModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      accountOrEmail: json['accountOrEmail'] ?? '',
      relationship: json['relationship'] ?? 'Trusted Contact',
      phone: json['phone'],
      notifyOnAlert: json['notifyOnAlert'] ?? true,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'accountOrEmail': accountOrEmail,
    'relationship': relationship,
    'phone': phone,
    'notifyOnAlert': notifyOnAlert,
    'createdAt': createdAt.toIso8601String(),
  };
}

class GroupMemberModel {
  final String userId;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final bool isAdmin;
  final DateTime joinedAt;

  GroupMemberModel({
    required this.userId,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.isAdmin = false,
    required this.joinedAt,
  });

  factory GroupMemberModel.fromJson(Map<String, dynamic> json) {
    return GroupMemberModel(
      userId: json['userId'] ?? json['id'] ?? '',
      username: json['username'] ?? '',
      displayName: json['displayName'] ?? json['username'] ?? 'Member',
      avatarUrl: json['avatarUrl'],
      isAdmin: json['isAdmin'] ?? json['admin'] ?? false,
      joinedAt: json['joinedAt'] != null
          ? DateTime.tryParse(json['joinedAt']) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

class CallSessionModel {
  final String id;
  final String conversationId;
  final String callerId;
  final String callerName;
  final String? callerAvatarUrl;
  final String receiverId;
  final String receiverName;
  final String? receiverAvatarUrl;
  final String callType; // AUDIO, VIDEO
  final String status; // RINGING, ACCEPTED, REJECTED, CANCELLED, ENDED, BUSY, MISSED, FAILED
  final DateTime startedAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;
  final int durationSeconds;
  final String? terminationReason;

  CallSessionModel({
    required this.id,
    required this.conversationId,
    required this.callerId,
    required this.callerName,
    this.callerAvatarUrl,
    required this.receiverId,
    required this.receiverName,
    this.receiverAvatarUrl,
    required this.callType,
    required this.status,
    required this.startedAt,
    this.answeredAt,
    this.endedAt,
    this.durationSeconds = 0,
    this.terminationReason,
  });

  factory CallSessionModel.fromJson(Map<String, dynamic> json) {
    return CallSessionModel(
      id: json['id'] ?? '',
      conversationId: json['conversationId'] ?? '',
      callerId: json['callerId'] ?? '',
      callerName: json['callerName'] ?? 'Caller',
      callerAvatarUrl: json['callerAvatarUrl'],
      receiverId: json['receiverId'] ?? '',
      receiverName: json['receiverName'] ?? 'Receiver',
      receiverAvatarUrl: json['receiverAvatarUrl'],
      callType: json['callType'] ?? 'VIDEO',
      status: json['status'] ?? 'RINGING',
      startedAt: json['startedAt'] != null
          ? DateTime.tryParse(json['startedAt']) ?? DateTime.now()
          : DateTime.now(),
      answeredAt: json['answeredAt'] != null
          ? DateTime.tryParse(json['answeredAt'])
          : null,
      endedAt: json['endedAt'] != null
          ? DateTime.tryParse(json['endedAt'])
          : null,
      durationSeconds: json['durationSeconds'] ?? 0,
      terminationReason: json['terminationReason'],
    );
  }
}
