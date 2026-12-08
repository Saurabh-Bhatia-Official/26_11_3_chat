import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/file_service.dart';

/// Rich interactive preview modal for images, PDFs, Office documents, audio, and video.
/// Shows file metadata (size, format, uploader, upload date), download progress,
/// open-in-new-tab, rename, and delete actions, plus graceful expired-URL handling.
class FilePreviewModal extends StatefulWidget {
  final String fileName;
  final String url;
  final String? fileId;
  final int? fileSize;
  final String? uploaderName;
  final DateTime? uploadedAt;
  final String? contentType;
  final bool canModify;
  final VoidCallback? onDeleted;
  final ValueChanged<String>? onRenamed;

  const FilePreviewModal({
    super.key,
    required this.fileName,
    required this.url,
    this.fileId,
    this.fileSize,
    this.uploaderName,
    this.uploadedAt,
    this.contentType,
    this.canModify = false,
    this.onDeleted,
    this.onRenamed,
  });

  static Future<void> show(
    BuildContext context, {
    required String fileName,
    required String url,
    String? fileId,
    int? fileSize,
    String? uploaderName,
    DateTime? uploadedAt,
    String? contentType,
    bool canModify = false,
    VoidCallback? onDeleted,
    ValueChanged<String>? onRenamed,
  }) {
    return showDialog(
      context: context,
      builder: (_) => FilePreviewModal(
        fileName: fileName,
        url: url,
        fileId: fileId,
        fileSize: fileSize,
        uploaderName: uploaderName,
        uploadedAt: uploadedAt,
        contentType: contentType,
        canModify: canModify,
        onDeleted: onDeleted,
        onRenamed: onRenamed,
      ),
    );
  }

  @override
  State<FilePreviewModal> createState() => _FilePreviewModalState();
}

class _FilePreviewModalState extends State<FilePreviewModal> {
  double? _downloadProgress;
  String? _errorText;
  late String _currentName;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _currentName = widget.fileName;
  }

  String get _ext {
    final name = _currentName;
    if (name.contains('.')) return name.split('.').last.toLowerCase();
    return '';
  }

  bool get _isImage {
    const imgs = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'svg'};
    return imgs.contains(_ext) ||
        (widget.contentType?.startsWith('image/') ?? false) ||
        widget.url.startsWith('data:image/');
  }

  String get _formattedSize {
    final bytes = widget.fileSize ?? 0;
    if (bytes <= 0) return 'Unknown size';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024.0;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024.0).toStringAsFixed(1)} MB';
  }

  Future<void> _download() async {
    setState(() {
      _downloadProgress = 0.05;
      _errorText = null;
    });
    try {
      await FileService.downloadFile(
        fileId: widget.fileId,
        url: widget.url,
        fileName: _currentName,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded $_currentName'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = 'File URL may be expired or unavailable.';
        });
      }
    } finally {
      if (mounted) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) setState(() => _downloadProgress = null);
        });
      }
    }
  }

  Future<void> _rename() async {
    if (widget.fileId == null || widget.fileId!.isEmpty) return;
    final ctrl = TextEditingController(text: _currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename File'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'File name',
            hintText: 'Enter new file name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty) return;

    setState(() => _isBusy = true);
    try {
      final updated = await FileService.renameFile(widget.fileId!, newName);
      if (mounted) {
        setState(() => _currentName = updated.displayName);
        widget.onRenamed?.call(updated.displayName);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Renamed to ${updated.displayName}'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _delete() async {
    if (widget.fileId == null || widget.fileId!.isEmpty) return;
    setState(() => _isBusy = true);
    try {
      await FileService.deleteFile(widget.fileId!);
      if (mounted) {
        Navigator.of(context).pop();
        widget.onDeleted?.call();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File deleted successfully'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _errorText = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fgColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? Colors.white60 : const Color(0xFF64748B);

    return Dialog(
      backgroundColor: bgColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.primaryColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _isImage ? Icons.image_rounded : Icons.description_rounded,
                      color: theme.primaryColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _currentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fgColor,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (_ext.isNotEmpty) _ext.toUpperCase(),
                            _formattedSize,
                            if (widget.uploaderName != null &&
                                widget.uploaderName!.isNotEmpty)
                              'By ${widget.uploaderName}',
                            if (widget.uploadedAt != null)
                              DateFormat.yMMMd().add_jm().format(
                                widget.uploadedAt!,
                              ),
                          ].join(' • '),
                          style: TextStyle(color: subColor, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (widget.canModify && widget.fileId != null) ...[
                    IconButton(
                      icon: Icon(Icons.edit_outlined, color: subColor),
                      tooltip: 'Rename file',
                      onPressed: _isBusy ? null : _rename,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Color(0xFFEF4444),
                      ),
                      tooltip: 'Delete file',
                      onPressed: _isBusy ? null : _delete,
                    ),
                  ],
                  IconButton(
                    icon: Icon(Icons.close, color: subColor),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            if (_downloadProgress != null)
              LinearProgressIndicator(
                value: _downloadProgress,
                minHeight: 3,
                color: theme.primaryColor,
              ),

            if (_errorText != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFEF4444),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorText!,
                        style: const TextStyle(
                          color: Color(0xFFEF4444),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Body
            Flexible(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _isImage
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: InteractiveViewer(
                          minScale: 0.5,
                          maxScale: 4.0,
                          child: _buildPreviewImage(),
                        ),
                      )
                    : Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? Colors.white12 : Colors.black12,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _ext == 'pdf'
                                  ? Icons.picture_as_pdf_rounded
                                  : Icons.insert_drive_file_rounded,
                              size: 56,
                              color: theme.primaryColor,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _currentName,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fgColor,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Format: ${_ext.isEmpty ? 'FILE' : _ext.toUpperCase()} • $_formattedSize',
                              style: TextStyle(color: subColor, fontSize: 13),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Preview this document in a new browser tab or download a local copy.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: subColor, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
              ),
            ),

            // Footer Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => FileService.openInNewTab(
                      fileId: widget.fileId,
                      fallbackUrl: widget.url,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open in New Tab'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primaryColor,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isBusy ? null : _download,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Download'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewImage() {
    if (widget.url.startsWith('data:image/')) {
      try {
        final commaIdx = widget.url.indexOf(',');
        final b64 = commaIdx != -1
            ? widget.url.substring(commaIdx + 1)
            : widget.url;
        return Image.memory(
          base64Decode(b64),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _brokenUrlPlaceholder(),
        );
      } catch (_) {
        return _brokenUrlPlaceholder();
      }
    }
    return Image.network(
      widget.url,
      fit: BoxFit.contain,
      loadingBuilder: (_, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        );
      },
      errorBuilder: (_, _, _) => _brokenUrlPlaceholder(),
    );
  }

  Widget _brokenUrlPlaceholder() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.broken_image_outlined, size: 48, color: Colors.grey),
        const SizedBox(height: 8),
        const Text(
          'Preview unavailable or file URL expired.',
          style: TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _download,
          icon: const Icon(Icons.refresh),
          label: const Text('Try Authorized Download'),
        ),
      ],
    );
  }
}

/// Bottom sheet listing all files uploaded in a conversation with preview, rename,
/// download, and delete controls.
class ConversationFilesSheet extends StatefulWidget {
  final String conversationId;
  final bool isAdmin;

  const ConversationFilesSheet({
    super.key,
    required this.conversationId,
    this.isAdmin = false,
  });

  static Future<void> show(
    BuildContext context, {
    required String conversationId,
    bool isAdmin = false,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ConversationFilesSheet(
        conversationId: conversationId,
        isAdmin: isAdmin,
      ),
    );
  }

  @override
  State<ConversationFilesSheet> createState() => _ConversationFilesSheetState();
}

class _ConversationFilesSheetState extends State<ConversationFilesSheet> {
  static const List<Map<String, String>> _categoryOptions = [
    {'id': 'ALL', 'label': 'All'},
    {'id': 'IMAGE', 'label': 'Images'},
    {'id': 'VIDEO', 'label': 'Videos'},
    {'id': 'DOCUMENT', 'label': 'Docs'},
    {'id': 'PDF', 'label': 'PDFs'},
    {'id': 'AUDIO', 'label': 'Audio'},
    {'id': 'OTHER', 'label': 'Other'},
  ];

  bool _loading = true;
  String? _error;
  List<FileMetadataModel> _files = [];
  String _selectedCategory = 'ALL';
  String _sortBy = 'date_desc';

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<FileMetadataModel> get _filteredFiles {
    final base = _files.where((f) {
      if (_selectedCategory == 'ALL') return true;
      if (_selectedCategory == 'OTHER') {
        return f.fileCategory == 'OTHER' ||
            f.fileCategory == 'ARCHIVE' ||
            f.fileCategory == 'SPREADSHEET' ||
            f.fileCategory == 'PRESENTATION';
      }
      return f.fileCategory.toUpperCase() == _selectedCategory;
    }).toList();
    switch (_sortBy) {
      case 'date_asc':
        base.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'name':
        base.sort(
          (a, b) =>
              a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
        );
        break;
      case 'size':
        base.sort((a, b) => b.fileSize.compareTo(a.fileSize));
        break;
      case 'date_desc':
      default:
        base.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
    }
    return base;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await FileService.getConversationFiles(widget.conversationId);
      if (mounted) {
        setState(() {
          _files = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);
    final meId = ApiService.currentUser.id;

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Icon(Icons.folder_copy_outlined, color: theme.primaryColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Shared Files (${_files.length})',
                    style: TextStyle(
                      color: fg,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.refresh, color: sub),
                  onPressed: _load,
                ),
                IconButton(
                  icon: Icon(Icons.close, color: sub),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              scrollDirection: Axis.horizontal,
              itemCount: _categoryOptions.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                if (i == _categoryOptions.length) {
                  return PopupMenuButton<String>(
                    color: bg,
                    onSelected: (v) => setState(() => _sortBy = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'date_desc', child: Text('Newest First')),
                      PopupMenuItem(value: 'date_asc', child: Text('Oldest First')),
                      PopupMenuItem(value: 'name', child: Text('Name (A-Z)')),
                      PopupMenuItem(value: 'size', child: Text('Largest First')),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.sort, size: 14),
                      label: const Text('Sort', style: TextStyle(fontSize: 11)),
                    ),
                  );
                }
                final opt = _categoryOptions[i];
                final id = opt['id']!;
                return ChoiceChip(
                  label: Text(opt['label']!, style: const TextStyle(fontSize: 11)),
                  selected: _selectedCategory == id,
                  onSelected: (_) => setState(() => _selectedCategory = id),
                );
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFEF4444)),
                    ),
                  )
                : _filteredFiles.isEmpty
                ? Center(
                    child: Text(
                      'No files shared in this category yet.',
                      style: TextStyle(color: sub),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _filteredFiles.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final f = _filteredFiles[i];
                      final canMod = widget.isAdmin || f.uploaderId == meId;
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                theme.primaryColor.withValues(alpha: 0.12),
                            child: Text(
                              f.fileExtension.isNotEmpty
                                  ? f.fileExtension.toUpperCase()
                                  : 'FILE',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: theme.primaryColor,
                              ),
                            ),
                          ),
                          title: Text(
                            f.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${f.formattedSize} • ${f.uploaderName} • ${DateFormat.yMMMd().format(f.createdAt)}',
                            style: TextStyle(color: sub, fontSize: 12),
                          ),
                          onTap: () => FilePreviewModal.show(
                            context,
                            fileName: f.displayName,
                            url: FileService.buildPreviewUrl(
                              fileId: f.id,
                              fallbackUrl: f.url,
                            ),
                            fileId: f.id,
                            fileSize: f.fileSize,
                            uploaderName: f.uploaderName,
                            uploadedAt: f.createdAt,
                            contentType: f.contentType,
                            canModify: canMod,
                            onDeleted: _load,
                            onRenamed: (_) => _load(),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.open_in_new, size: 19),
                                tooltip: 'Open in New Tab',
                                onPressed: () => FileService.openInNewTab(
                                  fileId: f.id,
                                  fallbackUrl: f.url,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.download_rounded, size: 20),
                                tooltip: 'Download',
                                onPressed: () => FileService.downloadFile(
                                  fileId: f.id,
                                  url: f.url,
                                  fileName: f.displayName,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
