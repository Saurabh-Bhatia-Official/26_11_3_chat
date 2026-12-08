import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/file_service.dart';
import '../services/voice_recorder/voice_recorder.dart';
import '../theme/app_appearance.dart';
import 'file_preview_modal.dart';
import 'safety_warning_dialog.dart';

class MessageBubble extends StatelessWidget {
  final MessageModel message;
  final MessageModel? replyToMessage;
  final bool isMe;
  final bool isSelected;
  final VoidCallback? onSelect;
  final VoidCallback? onReply;
  final Function(MessageModel message)? onEdit;
  final Function(MessageModel message)? onDeleteForMe;
  final Function(MessageModel message)? onDeleteForEveryone;
  final Function(MessageModel message, String emoji)? onReact;
  final Function(MessageModel message)? onForward;
  final Function(MessageModel message)? onPin;
  final VoidCallback? onJumpToReply;
  final Color? accentColor;
  final bool canDeleteEveryone;

  const MessageBubble({
    super.key,
    required this.message,
    this.replyToMessage,
    required this.isMe,
    this.isSelected = false,
    this.onSelect,
    this.onReply,
    this.onEdit,
    this.onDeleteForMe,
    this.onDeleteForEveryone,
    this.onReact,
    this.onForward,
    this.onPin,
    this.onJumpToReply,
    this.accentColor,
    this.canDeleteEveryone = false,
  });

  String? get _resolvedFileId {
    if (message.fileId != null && message.fileId!.isNotEmpty) {
      return message.fileId;
    }
    final raw = message.mediaUrl ?? '';
    final m = RegExp(r'/api/files/([0-9a-fA-F-]{8,})').firstMatch(raw);
    return m?.group(1);
  }

  String _resolvedPreviewUrl(String rawUrl) {
    return FileService.buildPreviewUrl(
      fileId: _resolvedFileId,
      fallbackUrl: rawUrl,
    );
  }

  void _showDeleteForMeDialog(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final dlgBg = isLight ? Colors.white : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: dlgBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline, color: Color(0xFF06B6D4)),
            const SizedBox(width: 8),
            Text(
              'Delete for Me?',
              style: TextStyle(
                color: fg,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'This message will be removed from your view only. Other participants will still be able to see it.',
          style: TextStyle(color: sub, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: sub),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              onDeleteForMe?.call(message);
            },
            child: const Text('Delete for Me'),
          ),
        ],
      ),
    );
  }

  void _showDeleteForEveryoneDialog(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final dlgBg = isLight ? Colors.white : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: dlgBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_forever, color: Color(0xFFEF4444)),
            const SizedBox(width: 8),
            Text(
              'Delete for Everyone?',
              style: TextStyle(
                color: fg,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'This message will be deleted for all participants in this chat and replaced with a placeholder.',
          style: TextStyle(color: sub, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: sub),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              onDeleteForEveryone?.call(message);
            },
            child: const Text('Delete for Everyone'),
          ),
        ],
      ),
    );
  }

  void _showMoreReactionsDialog(BuildContext context) {
    const emojis = [
      '👍', '👎', '❤️', '🔥', '😂', '😮', '😢', '😡',
      '🎉', '🚀', '👏', '🙏', '💯', '✅', '❌', '⭐',
      '😎', '🥳', '🤔', '😍', '🤝', '💡', '👀', '🎯',
    ];
    final isLight = Theme.of(context).brightness == Brightness.light;
    final myId = ApiService.currentUser.id;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF131D2E),
        title: Text(
          'React with Emoji',
          style: TextStyle(
            color: isLight ? const Color(0xFF0F172A) : Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SizedBox(
          width: 300,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: emojis.map((emoji) {
              final selected = message.hasUserReacted(myId, emoji);
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onReact?.call(message, emoji);
                },
                child: Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? Theme.of(context).primaryColor.withValues(alpha: 0.22)
                        : (isLight
                            ? const Color(0xFFF1F5F9)
                            : Colors.white.withValues(alpha: 0.08)),
                    borderRadius: BorderRadius.circular(12),
                    border: selected
                        ? Border.all(
                            color: Theme.of(context).primaryColor,
                            width: 1.5,
                          )
                        : null,
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 22)),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _showMessageActionsMenu(BuildContext context) {
    if (message.type == MessageType.system || message.isDeleted) return;

    final myId = ApiService.currentUser.id;
    final canEditMsg = isMe && message.canEdit(myId) && onEdit != null;
    final allowDeleteEveryone =
        (isMe || canDeleteEveryone) && onDeleteForEveryone != null;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final sheetBg = isLight ? Colors.white : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF64748B) : Colors.white54;
    final handleCol = isLight ? Colors.black26 : Colors.white24;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: handleCol,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (onReact != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ...['👍', '❤️', '😂', '😮', '😢', '🎉', '🚀'].map((emoji) {
                        final active = message.hasUserReacted(myId, emoji);
                        return InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            onReact?.call(message, emoji);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: active
                                  ? Theme.of(context)
                                      .primaryColor
                                      .withValues(alpha: 0.24)
                                  : (isLight
                                      ? const Color(0xFFF1F5F9)
                                      : Colors.white.withValues(alpha: 0.08)),
                              shape: BoxShape.circle,
                              border: active
                                  ? Border.all(
                                      color: Theme.of(context).primaryColor,
                                      width: 1.5,
                                    )
                                  : null,
                            ),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 19),
                            ),
                          ),
                        );
                      }),
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _showMoreReactionsDialog(context);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: isLight
                                ? const Color(0xFFF1F5F9)
                                : Colors.white.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.add, size: 19, color: fg),
                        ),
                      ),
                    ],
                  ),
                ),
              if (onReply != null)
                ListTile(
                  leading: const Icon(Icons.reply, color: Color(0xFF38BDF8)),
                  title: Text('Reply', style: TextStyle(color: fg)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onReply?.call();
                  },
                ),
              if (onForward != null)
                ListTile(
                  leading: const Icon(Icons.forward, color: Color(0xFF10B981)),
                  title: Text('Forward', style: TextStyle(color: fg)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onForward?.call(message);
                  },
                ),
              if (onPin != null)
                ListTile(
                  leading: Icon(
                    message.isPinned
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    color: const Color(0xFFF59E0B),
                  ),
                  title: Text(
                    message.isPinned ? 'Unpin Message' : 'Pin Message',
                    style: TextStyle(color: fg),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onPin?.call(message);
                  },
                ),
              if (message.content.isNotEmpty)
                ListTile(
                  leading: Icon(Icons.copy, color: sub),
                  title: Text('Copy text', style: TextStyle(color: fg)),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: message.content));
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Message copied')),
                      );
                    }
                  },
                ),
              if (canEditMsg)
                ListTile(
                  leading: const Icon(Icons.edit, color: Color(0xFF06B6D4)),
                  title: Text(
                    'Edit Message',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Available for 5 minutes after sending',
                    style: TextStyle(color: sub, fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onEdit?.call(message);
                  },
                ),
              if (onDeleteForMe != null)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline,
                    color: Color(0xFFF59E0B),
                  ),
                  title: Text(
                    'Delete for Me',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Hides message from your device only',
                    style: TextStyle(color: sub, fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _showDeleteForMeDialog(context);
                  },
                ),
              if (allowDeleteEveryone)
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever,
                    color: Color(0xFFEF4444),
                  ),
                  title: const Text(
                    'Delete for Everyone',
                    style: TextStyle(
                      color: Color(0xFFEF4444),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Removes message for all participants',
                    style: TextStyle(color: sub, fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _showDeleteForEveryoneDialog(context);
                  },
                ),
              if (message.type == MessageType.image &&
                  message.mediaUrl != null &&
                  message.mediaUrl!.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.download_rounded,
                    color: Color(0xFF10B981),
                  ),
                  title: Text(
                    'Download Image',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Save image file to your device',
                    style: TextStyle(color: sub, fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _downloadImage(context);
                  },
                ),
              if ((message.type == MessageType.file ||
                      message.type == MessageType.video) &&
                  message.mediaUrl != null &&
                  message.mediaUrl!.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.download_rounded,
                    color: Color(0xFF10B981),
                  ),
                  title: Text(
                    'Download Attachment',
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Save file to your device',
                    style: TextStyle(color: sub, fontSize: 11),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _downloadDocument(context);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _handleLinkClick(BuildContext context, String url) async {
    final report = await ApiService.scanUrl(url);
    final riskScore = report['riskScore'] as int? ?? 0;
    final isSuspicious = report['isSuspicious'] as bool? ?? false;
    final warnings = List<String>.from(report['warnings'] ?? []);

    if (isSuspicious && context.mounted) {
      showDialog(
        context: context,
        builder: (_) => SafetyWarningDialog(
          url: url,
          riskScore: riskScore,
          warnings: warnings,
          onProceedAnyway: () {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Opening $url in protected sandbox...')),
            );
          },
        ),
      );
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Verified safe URL: $url')));
      }
    }
  }

  void _downloadImage(BuildContext context) {
    if (message.mediaUrl == null || message.mediaUrl!.isEmpty) return;
    final filename =
        'image_${message.id.substring(0, message.id.length > 8 ? 8 : message.id.length)}.png';
    FileService.downloadFile(
      fileId: _resolvedFileId,
      url: _resolvedPreviewUrl(message.mediaUrl!),
      fileName: filename,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloading $filename...'),
        backgroundColor: const Color(0xFF10B981),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _downloadDocument(BuildContext context) {
    if (message.mediaUrl == null || message.mediaUrl!.isEmpty) return;
    final filename = message.content.isNotEmpty
        ? message.content
        : 'document_${message.id.substring(0, message.id.length > 8 ? 8 : message.id.length)}';
    FileService.downloadFile(
      fileId: _resolvedFileId,
      url: _resolvedPreviewUrl(message.mediaUrl!),
      fileName: filename,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloading $filename...'),
        backgroundColor: const Color(0xFF10B981),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _previewDocument(BuildContext context) {
    if (message.mediaUrl == null || message.mediaUrl!.isEmpty) return;
    final filename = message.content.isNotEmpty ? message.content : 'Document';
    FilePreviewModal.show(
      context,
      fileName: filename,
      url: _resolvedPreviewUrl(message.mediaUrl!),
      fileId: _resolvedFileId,
      fileSize: message.mediaBytes,
      uploaderName: message.senderName,
      uploadedAt: message.createdAt,
    );
  }

  void _showFullScreenImage(BuildContext context, String imageUrl) {
    FilePreviewModal.show(
      context,
      fileName: message.content.isNotEmpty && message.content != 'Shared an image'
          ? message.content
          : 'image_${message.id.substring(0, message.id.length > 8 ? 8 : message.id.length)}.png',
      url: _resolvedPreviewUrl(imageUrl),
      fileId: _resolvedFileId,
      fileSize: message.mediaBytes,
      uploaderName: message.senderName,
      uploadedAt: message.createdAt,
      contentType: 'image/png',
    );
  }

  Widget _buildImageContainer(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: const BoxConstraints(maxHeight: 220),
        child: Stack(
          children: [
            GestureDetector(
              onTap: () => _showFullScreenImage(context, message.mediaUrl!),
              child: _buildImageWidget(message.mediaUrl!),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: Tooltip(
                message: 'Download Image',
                child: Material(
                  color: Colors.black.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _downloadImage(context),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(
                        Icons.download_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentCard(BuildContext context, Color textColor) {
    final fileName = message.content.isNotEmpty ? message.content : 'Document';
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';

    Color iconColor;
    IconData iconData;

    switch (ext) {
      case 'pdf':
        iconColor = const Color(0xFFEF4444);
        iconData = Icons.picture_as_pdf;
        break;
      case 'doc':
      case 'docx':
        iconColor = const Color(0xFF3B82F6);
        iconData = Icons.description;
        break;
      case 'xls':
      case 'xlsx':
      case 'csv':
        iconColor = const Color(0xFF10B981);
        iconData = Icons.table_chart;
        break;
      case 'ppt':
      case 'pptx':
        iconColor = const Color(0xFFF97316);
        iconData = Icons.slideshow;
        break;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        iconColor = const Color(0xFFF59E0B);
        iconData = Icons.folder_zip;
        break;
      case 'txt':
      case 'json':
      case 'html':
      case 'dart':
      case 'java':
      case 'py':
      case 'js':
        iconColor = const Color(0xFF06B6D4);
        iconData = Icons.code;
        break;
      default:
        iconColor = const Color(0xFF8B5CF6);
        iconData = Icons.insert_drive_file;
    }

    String sizeStr = '';
    if (message.mediaBytes != null && message.mediaBytes! > 0) {
      final kb = message.mediaBytes! / 1024;
      sizeStr = kb > 1024
          ? '${(kb / 1024).toStringAsFixed(1)} MB'
          : '${kb.toStringAsFixed(1)} KB';
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _previewDocument(context),
        child: Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: iconColor.withOpacity(0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(iconData, color: iconColor, size: 24),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (ext.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: iconColor.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              ext.toUpperCase(),
                              style: TextStyle(
                                color: iconColor,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        if (sizeStr.isNotEmpty)
                          Text(
                            '$sizeStr • ',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                        const Text(
                          'Tap to preview',
                          style: TextStyle(
                            color: Color(0xFF06B6D4),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(
                  Icons.open_in_new_rounded,
                  color: Colors.white70,
                  size: 19,
                ),
                tooltip: 'Open in new tab',
                onPressed: () => FileService.openInNewTab(
                  fileId: _resolvedFileId,
                  fallbackUrl: message.mediaUrl!,
                ),
              ),
              IconButton(
                icon: Icon(Icons.download_rounded, color: iconColor, size: 22),
                tooltip: 'Download file',
                onPressed: () => _downloadDocument(context),
              ),
            ],
          ),
        ),
    );
  }

  Widget _buildImageWidget(String mediaUrl) {
    if (mediaUrl.startsWith('data:image/')) {
      try {
        final commaIdx = mediaUrl.indexOf(',');
        final base64Str = commaIdx != -1
            ? mediaUrl.substring(commaIdx + 1)
            : mediaUrl;
        final bytes = base64Decode(base64Str);
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          width: double.infinity,
          errorBuilder: (context, error, stackTrace) => const Padding(
            padding: EdgeInsets.all(16),
            child: Icon(Icons.broken_image, color: Colors.white54, size: 36),
          ),
        );
      } catch (_) {}
    }
    return Image.network(
      _resolvedPreviewUrl(mediaUrl),
      fit: BoxFit.cover,
      width: double.infinity,
      loadingBuilder: (ctx, child, progress) {
        if (progress == null) return child;
        return Container(
          height: 160,
          color: Colors.black12,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      },
      errorBuilder: (context, error, stackTrace) => const Padding(
        padding: EdgeInsets.all(16),
        child: Icon(Icons.broken_image, color: Colors.white54, size: 36),
      ),
    );
  }

  Widget _buildVideoCard(BuildContext context) {
    final fileName = message.content.isNotEmpty ? message.content : 'Video attachment';
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : 'MP4';
    String sizeStr = '';
    if (message.mediaBytes != null && message.mediaBytes! > 0) {
      final kb = message.mediaBytes! / 1024;
      sizeStr = kb > 1024
          ? '${(kb / 1024).toStringAsFixed(1)} MB'
          : '${kb.toStringAsFixed(1)} KB';
    }
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFEC4899).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEC4899).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.play_circle_fill_rounded,
              color: Color(0xFFEC4899),
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${ext.toUpperCase()}${sizeStr.isNotEmpty ? " • $sizeStr" : ""} • Video',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.open_in_new_rounded, color: Colors.white70, size: 19),
            tooltip: 'Open Video',
            onPressed: () {
              if (message.mediaUrl != null) {
                FileService.openInNewTab(
                  fileId: _resolvedFileId,
                  fallbackUrl: message.mediaUrl!,
                );
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.download_rounded, color: Color(0xFFEC4899), size: 22),
            tooltip: 'Download Video',
            onPressed: () => _downloadDocument(context),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    if (message.type == MessageType.system) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: isLight
                ? Colors.white.withValues(alpha: 0.88)
                : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isLight ? const Color(0xFFCBD5E1) : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  message.content,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isLight ? const Color(0xFF334155) : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                DateFormat.jm().format(message.createdAt),
                style: TextStyle(
                  color: isLight ? const Color(0xFF64748B) : Colors.white38,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appearance = AppAppearancePreferences.current.value;
    final cornerRadius = switch (appearance.bubbleStyle) {
      MessageBubbleStyle.rounded => 16.0,
      MessageBubbleStyle.soft => 22.0,
      MessageBubbleStyle.square => 6.0,
    };

    final primaryColor = accentColor ?? theme.primaryColor;
    final bubbleColor = isMe
        ? primaryColor.withValues(alpha: 0.92)
        : (isDark ? const Color(0xFF1E293B) : Colors.white);
    final textColor = isMe
        ? Colors.white
        : (isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A));

    final effectiveAvatarUrl =
        message.senderAvatarUrl ??
        (isMe ? ApiService.currentUser.avatarUrl : null);

    final avatarWidget = Tooltip(
      message: message.senderName,
      child: CircleAvatar(
        radius: 14,
        backgroundColor: primaryColor.withValues(alpha: 0.2),
        backgroundImage:
            (effectiveAvatarUrl != null && effectiveAvatarUrl.isNotEmpty)
            ? NetworkImage(effectiveAvatarUrl)
            : null,
        child: (effectiveAvatarUrl == null || effectiveAvatarUrl.isEmpty)
            ? Text(
                message.senderName.isNotEmpty
                    ? message.senderName[0].toUpperCase()
                    : '?',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: primaryColor,
                ),
              )
            : null,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[avatarWidget, const SizedBox(width: 8)],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.75 > 500
                    ? 500
                    : MediaQuery.of(context).size.width * 0.75,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: isMe
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 4,
                      right: 4,
                      bottom: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            isMe
                                ? 'You (${message.senderName})'
                                : message.senderName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isMe
                                  ? (isDark ? Colors.white60 : const Color(0xFF334155))
                                  : primaryColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (message.isPinned) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.push_pin,
                            size: 12,
                            color: Color(0xFFF59E0B),
                          ),
                        ],
                        if (isSelected) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF06B6D4),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'SELECTED',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                        if (!message.isDeleted) ...[
                          const SizedBox(width: 4),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _showMessageActionsMenu(context),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Icon(
                                Icons.more_horiz,
                                size: 14,
                                color: isMe
                                    ? Colors.white54
                                    : primaryColor.withOpacity(0.7),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: onSelect,
                    onLongPress: () => _showMessageActionsMenu(context),
                    onSecondaryTap: () => _showMessageActionsMenu(context),
                    child: AnimatedContainer(
                      duration: appearance.reducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: bubbleColor,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(cornerRadius),
                          topRight: Radius.circular(cornerRadius),
                          bottomLeft: Radius.circular(isMe ? cornerRadius : 4),
                          bottomRight: Radius.circular(isMe ? 4 : cornerRadius),
                        ),
                        border: isSelected
                            ? Border.all(
                                color: const Color(0xFF06B6D4),
                                width: 2.5,
                              )
                            : null,
                        boxShadow: [
                          if (isSelected)
                            BoxShadow(
                              color: const Color(
                                0xFF06B6D4,
                              ).withValues(alpha: 0.4),
                              blurRadius: 12,
                              spreadRadius: 2,
                            )
                          else
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                        ],
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (message.isDeleted)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.block,
                                    size: 14,
                                    color: textColor.withOpacity(0.6),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'This message was deleted',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic,
                                      color: textColor.withOpacity(0.6),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            if (message.isForwarded)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.forward_rounded,
                                      size: 13,
                                      color: textColor.withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      message.forwardedFromName != null &&
                                              message.forwardedFromName!.isNotEmpty
                                          ? 'Forwarded from ${message.forwardedFromName}'
                                          : 'Forwarded',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontStyle: FontStyle.italic,
                                        color: textColor.withValues(alpha: 0.7),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (message.replyToId != null)
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: onJumpToReply,
                                child: Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.12),
                                    border: const Border(
                                      left: BorderSide(
                                        color: Color(0xFF38BDF8),
                                        width: 2,
                                      ),
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (replyToMessage == null || replyToMessage!.isDeleted)
                                            ? 'Original message'
                                            : replyToMessage!.senderName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isMe
                                              ? Colors.white70
                                              : primaryColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        (replyToMessage == null || replyToMessage!.isDeleted)
                                            ? 'Original message was deleted'
                                            : (replyToMessage!.content.isNotEmpty
                                                ? replyToMessage!.content
                                                : '[${replyToMessage!.type.name.toUpperCase()} Attachment]'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontStyle: (replyToMessage == null || replyToMessage!.isDeleted)
                                              ? FontStyle.italic
                                              : FontStyle.normal,
                                          color: textColor.withValues(
                                            alpha: 0.82,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            // Safety Flag Banner
                            if (message.safetyFlagged)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFFEF4444,
                                  ).withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(
                                      0xFFEF4444,
                                    ).withOpacity(0.5),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.shield_outlined,
                                      color: Color(0xFFEF4444),
                                      size: 14,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Smart Guardian Flagged Link',
                                      style: TextStyle(
                                        color: Color(0xFFEF4444),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // Media Content
                            if (message.type == MessageType.image &&
                                message.mediaUrl != null)
                              _buildImageContainer(context),

                            // Document File Attachment Content
                            if (message.type == MessageType.file &&
                                message.mediaUrl != null)
                              _buildDocumentCard(context, textColor),

                            // Video Attachment Content
                            if (message.type == MessageType.video &&
                                message.mediaUrl != null)
                              _buildVideoCard(context),

                            // Real Interactive Voice Note Player
                            if (message.type == MessageType.audio)
                              VoiceMessagePlayer(
                                audioUrl: message.mediaUrl != null
                                    ? _resolvedPreviewUrl(message.mediaUrl!)
                                    : null,
                                isMe: isMe,
                                primaryColor: primaryColor,
                                textColor: textColor,
                              ),

                            // Text Content with Link Interceptor
                            if (message.content.isNotEmpty &&
                                message.type != MessageType.file &&
                                message.type != MessageType.video &&
                                !(message.type == MessageType.image &&
                                    (message.content == 'Shared an image' ||
                                        message.content.isEmpty)))
                              _buildContentText(context, textColor),
                            if (message.reactions.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: message.reactions.entries.map((entry) {
                                  final reactedByMe = message.hasUserReacted(
                                    ApiService.currentUser.id,
                                    entry.key,
                                  );
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: onReact != null
                                        ? () => onReact!(message, entry.key)
                                        : null,
                                    onLongPress: onReact != null
                                        ? () => _showMoreReactionsDialog(context)
                                        : null,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: reactedByMe
                                            ? (isMe
                                                ? Colors.white.withValues(alpha: 0.28)
                                                : primaryColor.withValues(alpha: 0.22))
                                            : (isLight
                                                ? const Color(0xFFF1F5F9)
                                                : Colors.black.withValues(alpha: 0.16)),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: reactedByMe
                                              ? (isMe ? Colors.white : primaryColor)
                                              : (isLight
                                                  ? const Color(0xFFCBD5E1)
                                                  : Colors.white.withValues(alpha: 0.14)),
                                        ),
                                      ),
                                      child: Text(
                                        '${entry.key} ${entry.value}',
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],

                          const SizedBox(height: 4),
                          // Timestamp & Status
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (message.isEdited && !message.isDeleted) ...[
                                Text(
                                  'Edited • ',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontStyle: FontStyle.italic,
                                    fontWeight: FontWeight.w500,
                                    color: textColor.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                              Text(
                                DateFormat.jm().format(message.createdAt),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: textColor.withValues(alpha: 0.65),
                                ),
                              ),
                              if (isMe && !message.isDeleted) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  message.syncStatus == 'PENDING'
                                      ? Icons.schedule_rounded
                                      : (message.deliveryStatus == 'SENT'
                                            ? Icons.done_rounded
                                            : Icons.done_all_rounded),
                                  size: 13,
                                  color: message.deliveryStatus == 'READ'
                                      ? const Color(0xFF38BDF8)
                                      : textColor.withValues(alpha: 0.65),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isMe) ...[const SizedBox(width: 8), avatarWidget],
        ],
      ),
    );
  }

  Widget _buildContentText(BuildContext context, Color textColor) {
    final text = message.content;
    final urlRegex = RegExp(r'https?://[^\s]+');
    final match = urlRegex.firstMatch(text);

    if (match == null) {
      return Text(text, style: TextStyle(color: textColor, fontSize: 14));
    }

    final before = text.substring(0, match.start);
    final url = match.group(0)!;
    final after = text.substring(match.end);

    return RichText(
      text: TextSpan(
        style: TextStyle(color: textColor, fontSize: 14),
        children: [
          if (before.isNotEmpty) TextSpan(text: before),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: InkWell(
              onTap: () => _handleLinkClick(context, url),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: message.safetyFlagged
                      ? const Color(0xFFEF4444).withOpacity(0.2)
                      : Colors.blue.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  url,
                  style: TextStyle(
                    color: message.safetyFlagged
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF60A5FA),
                    decoration: TextDecoration.underline,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          if (after.isNotEmpty) TextSpan(text: after),
        ],
      ),
    );
  }
}

class VoiceMessagePlayer extends StatefulWidget {
  final String? audioUrl;
  final bool isMe;
  final Color primaryColor;
  final Color textColor;

  const VoiceMessagePlayer({
    super.key,
    required this.audioUrl,
    required this.isMe,
    required this.primaryColor,
    required this.textColor,
  });

  @override
  State<VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
}

class _VoiceMessagePlayerState extends State<VoiceMessagePlayer> {
  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 4);

  @override
  void dispose() {
    if (_isPlaying) {
      VoiceRecorderService.stopAudio();
    }
    super.dispose();
  }

  void _togglePlay() {
    if (widget.audioUrl == null || widget.audioUrl!.isEmpty) return;

    if (_isPlaying) {
      VoiceRecorderService.pauseAudio();
      setState(() => _isPlaying = false);
    } else {
      setState(() => _isPlaying = true);
      VoiceRecorderService.playAudio(
        widget.audioUrl!,
        onEnded: () {
          if (mounted) {
            setState(() {
              _isPlaying = false;
              _position = Duration.zero;
            });
          }
        },
        onProgress: (pos, dur) {
          if (mounted) {
            setState(() {
              _position = pos;
              if (dur.inMilliseconds > 0) _duration = dur;
            });
          }
        },
      );
    }
  }

  String _format(Duration d) {
    final m = (d.inSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: widget.primaryColor,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    _isPlaying ? Icons.pause : Icons.play_arrow,
                    color: Colors.white,
                    size: 20,
                  ),
                  onPressed: _togglePlay,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: SizedBox(
                  width: 110,
                  height: 24,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(14, (i) {
                      final waveHeight = _isPlaying
                          ? ((i + (_position.inMilliseconds ~/ 150)) % 5 + 1) *
                                    3.8 +
                                4
                          : (i % 3 + 1) * 5.0 + 4;
                      final isPlayed = (i / 14.0) <= progress;
                      return Container(
                        width: 3.5,
                        height: waveHeight,
                        decoration: BoxDecoration(
                          color: isPlayed
                              ? widget.primaryColor
                              : (widget.isMe ? Colors.white38 : Colors.white24),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      );
                    }),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _isPlaying ? _format(_position) : _format(_duration),
                style: TextStyle(
                  color: widget.textColor.withValues(alpha: 0.8),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (_isPlaying) ...[
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation<Color>(widget.primaryColor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
