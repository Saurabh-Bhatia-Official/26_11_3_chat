import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/file_service.dart';
import 'file_preview_modal.dart';

/// Dedicated File Organization modal separating accessible files across chats
/// into Images, Videos, Documents, PDFs, Audio, and Other files with search & sorting.
class FileOrganizerModal extends StatefulWidget {
  final String? initialConversationId;
  final String? conversationTitle;

  const FileOrganizerModal({
    super.key,
    this.initialConversationId,
    this.conversationTitle,
  });

  static Future<void> show(
    BuildContext context, {
    String? conversationId,
    String? conversationTitle,
  }) {
    return showDialog(
      context: context,
      builder: (_) => FileOrganizerModal(
        initialConversationId: conversationId,
        conversationTitle: conversationTitle,
      ),
    );
  }

  @override
  State<FileOrganizerModal> createState() => _FileOrganizerModalState();
}

class _FileOrganizerModalState extends State<FileOrganizerModal> {
  static const List<Map<String, dynamic>> _categories = [
    {'id': 'ALL', 'label': 'All Files', 'icon': Icons.folder_copy_outlined},
    {'id': 'IMAGE', 'label': 'Images', 'icon': Icons.image_outlined},
    {'id': 'VIDEO', 'label': 'Videos', 'icon': Icons.videocam_outlined},
    {'id': 'DOCUMENT', 'label': 'Documents', 'icon': Icons.description_outlined},
    {'id': 'PDF', 'label': 'PDFs', 'icon': Icons.picture_as_pdf_outlined},
    {'id': 'AUDIO', 'label': 'Audio', 'icon': Icons.audiotrack_outlined},
    {'id': 'OTHER', 'label': 'Other Files', 'icon': Icons.inventory_2_outlined},
  ];

  String _selectedCategory = 'ALL';
  String _sortBy = 'date'; // date, name, size, type
  String _sortDir = 'desc';
  String _searchQuery = '';
  bool _loading = true;
  String? _error;
  List<FileMetadataModel> _files = [];
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Backend supports exact categories + ALL; for "OTHER" we fetch ALL and filter
      // spreadsheets, presentations, archives, and OTHER client-side cleanly.
      final apiCategory = _selectedCategory == 'OTHER' ? null : _selectedCategory;
      final fetched = await FileService.getAccessibleFiles(
        category: apiCategory,
        conversationId: widget.initialConversationId,
        query: _searchQuery,
        sortBy: _sortBy,
        sortDir: _sortDir,
      );
      final filtered = _selectedCategory == 'OTHER'
          ? fetched
              .where(
                (f) =>
                    f.fileCategory == 'OTHER' ||
                    f.fileCategory == 'ARCHIVE' ||
                    f.fileCategory == 'SPREADSHEET' ||
                    f.fileCategory == 'PRESENTATION',
              )
              .toList()
          : fetched;
      if (mounted) {
        setState(() {
          _files = filtered;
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

  IconData _iconForCategory(String category) {
    switch (category.toUpperCase()) {
      case 'IMAGE':
        return Icons.image_rounded;
      case 'VIDEO':
        return Icons.movie_outlined;
      case 'PDF':
        return Icons.picture_as_pdf_rounded;
      case 'DOCUMENT':
        return Icons.article_outlined;
      case 'SPREADSHEET':
        return Icons.table_chart_outlined;
      case 'PRESENTATION':
        return Icons.slideshow_outlined;
      case 'AUDIO':
        return Icons.headphones_rounded;
      case 'ARCHIVE':
        return Icons.folder_zip_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);
    final borderCol = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final tileBg = isDark ? const Color(0xFF182234) : const Color(0xFFF8FAFC);
    final meId = ApiService.currentUser.id;
    final size = MediaQuery.of(context).size;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Container(
        width: size.width > 760 ? 700 : size.width - 32,
        height: size.height > 680 ? 620 : size.height - 48,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderCol, width: 1.2),
        ),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.folder_copy_rounded,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.conversationTitle != null
                              ? '${widget.conversationTitle} • Files'
                              : 'Files & Media Organizer',
                          style: TextStyle(
                            color: fg,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${_files.length} accessible file(s)',
                          style: TextStyle(color: sub, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    icon: Icon(Icons.refresh, color: sub),
                    onPressed: _loadFiles,
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(Icons.close, color: sub),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Search & Sort row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      style: TextStyle(color: fg, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'Search files by name...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _searchQuery = '');
                                  _loadFiles();
                                },
                              )
                            : null,
                      ),
                      onChanged: (val) {
                        setState(() => _searchQuery = val);
                        _loadFiles();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  PopupMenuButton<String>(
                    tooltip: 'Sort files',
                    color: bg,
                    onSelected: (value) {
                      final parts = value.split(':');
                      setState(() {
                        _sortBy = parts[0];
                        _sortDir = parts[1];
                      });
                      _loadFiles();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'date:desc', child: Text('Newest First')),
                      PopupMenuItem(value: 'date:asc', child: Text('Oldest First')),
                      PopupMenuItem(value: 'name:asc', child: Text('Name (A-Z)')),
                      PopupMenuItem(value: 'size:desc', child: Text('Largest First')),
                      PopupMenuItem(value: 'type:asc', child: Text('File Type')),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tileBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderCol),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sort_rounded, size: 16, color: sub),
                          const SizedBox(width: 6),
                          Text(
                            'Sort',
                            style: TextStyle(
                              color: fg,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Category chips
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final cat = _categories[i];
                  final id = cat['id'] as String;
                  final selected = _selectedCategory == id;
                  return ChoiceChip(
                    avatar: Icon(
                      cat['icon'] as IconData,
                      size: 15,
                      color: selected
                          ? theme.colorScheme.primary
                          : sub,
                    ),
                    label: Text(cat['label'] as String),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _selectedCategory = id);
                      _loadFiles();
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Divider(color: borderCol, height: 1),

            // File list / grid
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              style: const TextStyle(color: Color(0xFFEF4444)),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: _loadFiles,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _files.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_off_outlined,
                            size: 42,
                            color: sub.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No files match this filter.',
                            style: TextStyle(color: sub, fontSize: 13),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _files.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final f = _files[i];
                        final canMod = f.uploaderId == meId;
                        final dateStr = DateFormat.yMMMd().add_jm().format(
                          f.createdAt.toLocal(),
                        );
                        return Container(
                          decoration: BoxDecoration(
                            color: tileBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderCol),
                          ),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: theme.colorScheme.primary
                                  .withValues(alpha: 0.14),
                              child: Icon(
                                _iconForCategory(f.fileCategory),
                                color: theme.colorScheme.primary,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              f.displayName,
                              style: TextStyle(
                                color: fg,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${f.fileCategory} • ${f.fileExtension.isNotEmpty ? f.fileExtension.toUpperCase() : "FILE"} • ${f.formattedSize} • ${f.uploaderName} • $dateStr',
                              style: TextStyle(color: sub, fontSize: 11.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                              onDeleted: _loadFiles,
                              onRenamed: (_) => _loadFiles(),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(Icons.open_in_new, size: 18, color: sub),
                                  tooltip: 'Open',
                                  onPressed: () => FileService.openInNewTab(
                                    fileId: f.id,
                                    fallbackUrl: f.url,
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.download_rounded,
                                    size: 20,
                                    color: theme.colorScheme.primary,
                                  ),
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
      ),
    );
  }
}
