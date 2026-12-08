import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/file_picker_helper.dart';
import '../services/api_service.dart';
import '../services/offline_sync_service.dart';
import '../theme/app_appearance.dart';
import '../theme/app_typography.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import '../widgets/software_logo_widget.dart';
import '../widgets/camera_capture_dialog.dart';
import '../services/permission_service.dart';

class IdentitySettingsView extends StatefulWidget {
  final AppThemeMode currentThemeMode;
  final Function(AppThemeMode) onThemeChanged;
  final VoidCallback? onLogout;

  const IdentitySettingsView({
    super.key,
    required this.currentThemeMode,
    required this.onThemeChanged,
    this.onLogout,
  });

  @override
  State<IdentitySettingsView> createState() => _IdentitySettingsViewState();
}

class _IdentitySettingsViewState extends State<IdentitySettingsView> {
  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _bioController;
  late final TextEditingController _statusController;
  late final TextEditingController _avatarUrlController;

  bool _isSaving = false;
  bool _isUploadingAvatar = false;
  bool _isPrivate = false;
  Uint8List? _pickedAvatarBytes;
  String? _pickedAvatarFilename;

  // Section expansion state for organized navigation: Profile -> Settings
  String _activeSection =
      'profile'; // 'profile', 'customization', 'privacy', 'notifications', 'chat', 'storage', 'about'

  // Additional settings state
  bool _notifySound = true;
  bool _notifyVibrate = true;
  bool _sendOnEnter = true;
  bool _autoDownloadMedia = true;

  final List<String> _quickStatusList = [
    'Available',
    'Coding 💻',
    'In a match ♟️',
    'Busy ⛔',
    'On Mobile 📱',
    'Shields up! 🛡️',
  ];

  bool get _isLight => Theme.of(context).brightness == Brightness.light;
  Color get _textPrimary => _isLight ? const Color(0xFF0F172A) : Colors.white;
  Color get _textSecondary => _isLight ? const Color(0xFF475569) : Colors.white70;
  Color get _textMuted => _isLight ? const Color(0xFF64748B) : Colors.white54;
  Color get _subtleSurface => _isLight ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B);
  Color get _subtleTile => _isLight ? const Color(0xFFF8FAFC) : Colors.white.withValues(alpha: 0.035);
  Color get _subtleBorder => _isLight ? const Color(0xFFE2E8F0) : Colors.white12;
  Color get _cardDialogBg => _isLight ? Colors.white : const Color(0xFF131D2E);
  Color get _accentColor => Theme.of(context).colorScheme.primary;

  @override
  void initState() {
    super.initState();
    final user = ApiService.currentUser;
    _isPrivate = user.isPrivate;
    _nameController = TextEditingController(text: user.displayName);
    _usernameController = TextEditingController(text: user.username);
    _emailController = TextEditingController(text: user.email ?? '');
    _phoneController = TextEditingController(text: user.phone ?? '');
    _bioController = TextEditingController(text: user.bio);
    _statusController = TextEditingController(text: user.statusMessage);
    _avatarUrlController = TextEditingController(text: user.avatarUrl ?? '');
    ApiService.currentUserNotifier.addListener(_onUserChanged);
    _loadLocalSettings();
  }

  Future<void> _loadLocalSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _notifySound = prefs.getBool('pref_notify_sound') ?? true;
        _notifyVibrate = prefs.getBool('pref_notify_vibrate') ?? true;
        _sendOnEnter = prefs.getBool('pref_send_on_enter') ?? true;
        _autoDownloadMedia = prefs.getBool('pref_auto_download_media') ?? true;
      });
    } catch (_) {}
  }

  Future<void> _setLocalBoolPref(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  void _onUserChanged() {
    final user = ApiService.currentUserNotifier.value;
    if (user != null && mounted) {
      setState(() {
        _isPrivate = user.isPrivate;
        _nameController.text = user.displayName;
        _usernameController.text = user.username;
        _emailController.text = user.email ?? '';
        _phoneController.text = user.phone ?? '';
        _bioController.text = user.bio;
        _statusController.text = user.statusMessage;
        _avatarUrlController.text = user.avatarUrl ?? '';
      });
    }
  }

  @override
  void dispose() {
    ApiService.currentUserNotifier.removeListener(_onUserChanged);
    _nameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _bioController.dispose();
    _statusController.dispose();
    _avatarUrlController.dispose();
    super.dispose();
  }

  ImageProvider? _getAvatarImageProvider() {
    if (_pickedAvatarBytes != null) {
      return MemoryImage(_pickedAvatarBytes!);
    }
    final url = _avatarUrlController.text.trim();
    if (url.isNotEmpty) {
      if (url.startsWith('data:image')) {
        try {
          final commaIdx = url.indexOf(',');
          final base64Str = commaIdx != -1 ? url.substring(commaIdx + 1) : url;
          return MemoryImage(base64Decode(base64Str));
        } catch (_) {}
      } else {
        return NetworkImage(url);
      }
    }
    return null;
  }

  void _pickAvatarFromDevice() {
    _showAvatarSourcePicker();
  }

  void _showAvatarSourcePicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(
            color: const Color(0xFF06B6D4).withValues(alpha: 0.35),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Row(
                children: [
                  Icon(Icons.add_a_photo, color: Color(0xFF06B6D4), size: 20),
                  SizedBox(width: 10),
                  Text(
                    'Update Profile Picture',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Choose how you would like to select or capture your profile photo:',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              const SizedBox(height: 18),

              // Source 1: Device Camera
              _buildAvatarOptionTile(
                icon: Icons.photo_camera,
                color: const Color(0xFF06B6D4),
                title: 'Take Photo with Camera',
                subtitle:
                    'Capture a picture using your camera with preview & retake',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _captureAvatarCamera();
                },
              ),
              const SizedBox(height: 10),

              // Source 2: Photo Gallery
              _buildAvatarOptionTile(
                icon: Icons.photo_library,
                color: const Color(0xFF10B981),
                title: 'Choose from Gallery',
                subtitle: 'Select an image from device gallery or photos',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAvatarFromGallery();
                },
              ),
              const SizedBox(height: 10),

              // Source 3: File Storage
              _buildAvatarOptionTile(
                icon: Icons.folder_open,
                color: const Color(0xFF8B5CF6),
                title: 'Choose from File Storage',
                subtitle: 'Browse your device file system for an image',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAvatarFromFileStorage();
                },
              ),
              const SizedBox(height: 10),

              // Source 4: Image URL
              _buildAvatarOptionTile(
                icon: Icons.link,
                color: const Color(0xFFF59E0B),
                title: 'Enter Image URL',
                subtitle: 'Provide a direct HTTPS link to an image',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _editAvatarUrlDirectly();
                },
              ),

              if (_avatarUrlController.text.isNotEmpty ||
                  _pickedAvatarBytes != null) ...[
                const SizedBox(height: 10),
                _buildAvatarOptionTile(
                  icon: Icons.delete_outline,
                  color: const Color(0xFFEF4444),
                  title: 'Remove Photo',
                  subtitle: 'Clear custom picture and restore default initials',
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _removeAvatar();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarOptionTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios,
              color: Colors.white38,
              size: 12,
            ),
          ],
        ),
      ),
    );
  }

  void _captureAvatarCamera() async {
    final result = await CameraCaptureHelper.captureWithCamera(
      context,
      onFallbackGallery: _pickAvatarFromGallery,
    );
    if (result != null && mounted) {
      await _uploadAndApplyAvatar(result.bytes, result.filename);
    }
  }

  void _pickAvatarFromGallery() async {
    final hasPerm = await PermissionService.requestPermission(
      context,
      AppPermissionType.photos,
      showRationale: true,
    );
    if (!hasPerm) return;

    try {
      final picked = await FilePickerHelper.pickImage(context: context);
      if (picked != null && picked.bytes.isNotEmpty && mounted) {
        await _uploadAndApplyAvatar(picked.bytes, picked.name);
      }
    } catch (e) {
      debugPrint('Error picking from gallery: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick photo from gallery: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _pickAvatarFromFileStorage() async {
    final hasPerm = await PermissionService.requestPermission(
      context,
      AppPermissionType.photos,
      showRationale: true,
    );
    if (!hasPerm) return;

    try {
      final picked = await FilePickerHelper.pickDocument(
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif'],
      );
      if (picked != null && picked.bytes.isNotEmpty && mounted) {
        await _uploadAndApplyAvatar(picked.bytes, picked.name);
      }
    } catch (e) {
      debugPrint('Error picking file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick image file: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _editAvatarUrlDirectly() {
    final controller = TextEditingController(text: _avatarUrlController.text);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Enter Image URL',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'https://images.unsplash.com/...',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: const Color(0xFF1E293B),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white54),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final newUrl = controller.text.trim();
              Navigator.of(ctx).pop();
              if (newUrl.isNotEmpty) {
                final oldUrl = _avatarUrlController.text;
                try {
                  await ApiService.updateProfile(avatarUrl: newUrl);
                  if (mounted) {
                    setState(() {
                      _avatarUrlController.text = newUrl;
                      _pickedAvatarBytes = null;
                    });
                  }
                } catch (e) {
                  if (mounted) {
                    _avatarUrlController.text = oldUrl;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Could not update profile picture: ${e.toString().replaceAll('Exception: ', '')}',
                        ),
                        backgroundColor: const Color(0xFFEF4444),
                      ),
                    );
                  }
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _uploadAndApplyAvatar(Uint8List bytes, String filename) async {
    setState(() {
      _pickedAvatarBytes = bytes;
      _pickedAvatarFilename = filename;
      _isUploadingAvatar = true;
    });

    try {
      final uploadedUrl = await ApiService.uploadMedia(bytes, filename);
      if (uploadedUrl == null || uploadedUrl.isEmpty) {
        throw const FormatException(
          'The media service did not return a file URL.',
        );
      }
      await ApiService.updateProfile(avatarUrl: uploadedUrl);
      if (mounted) {
        setState(() {
          _avatarUrlController.text = uploadedUrl;
          _pickedAvatarBytes = null;
          _pickedAvatarFilename = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Profile picture updated successfully ($filename)!',
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not update profile picture: ${e.toString().replaceAll('Exception: ', '')}',
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
      }
    }
  }

  void _removeAvatar() async {
    final oldBytes = _pickedAvatarBytes;
    final oldFilename = _pickedAvatarFilename;
    final oldUrl = _avatarUrlController.text;
    setState(() => _isUploadingAvatar = true);

    try {
      await ApiService.updateProfile(avatarUrl: '');
      if (mounted) {
        setState(() {
          _pickedAvatarBytes = null;
          _pickedAvatarFilename = null;
          _avatarUrlController.clear();
          _isUploadingAvatar = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Avatar removed. Initials will be used.'),
            backgroundColor: Color(0xFF06B6D4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _pickedAvatarBytes = oldBytes;
          _pickedAvatarFilename = oldFilename;
          _avatarUrlController.text = oldUrl;
          _isUploadingAvatar = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not remove profile picture: ${e.toString().replaceAll('Exception: ', '')}',
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _resetAppearanceToDefault() async {
    await AppTheme.setTheme(AppThemeMode.obsidianCyber);
    widget.onThemeChanged(AppThemeMode.obsidianCyber);
    await AppTypography.setGlobalScale(AppTypography.defaultScale);
    await AppTypography.setChatScale(AppTypography.defaultScale);
    await AppAppearancePreferences.setWallpaper(ChatWallpaper.aurora);
    await AppAppearancePreferences.setBubbleStyle(MessageBubbleStyle.rounded);
    await AppAppearancePreferences.setReducedMotion(false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.refresh, color: Colors.white, size: 20),
              SizedBox(width: 8),
              Text('Appearance reset to defaults.'),
            ],
          ),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    }
  }

  void _setPrivacyMode(bool isPrivate) async {
    final previousValue = _isPrivate;
    setState(() => _isPrivate = isPrivate);
    try {
      await ApiService.setPrivacyMode(isPrivate);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 2000),
            backgroundColor: isPrivate
                ? const Color(0xFFFBBF24)
                : const Color(0xFF10B981),
            content: Row(
              children: [
                Icon(
                  isPrivate ? Icons.lock : Icons.public,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isPrivate
                        ? 'Account converted to Private Account! Confirmation required before other users can chat with you.'
                        : 'Account converted to Public Account! Open direct messaging enabled.',
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPrivate = previousValue);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not update privacy settings: ${e.toString().replaceAll('Exception: ', '')}',
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _saveProfile() async {
    setState(() => _isSaving = true);

    try {
      await ApiService.updateProfile(
        displayName: _nameController.text.trim(),
        username: _usernameController.text.trim(),
        email: _emailController.text.trim(),
        phone: _phoneController.text.trim(),
        bio: _bioController.text.trim(),
        avatarUrl: _avatarUrlController.text.trim(),
        statusMessage: _statusController.text.trim(),
        themePreference: widget.currentThemeMode.name,
        isPrivate: _isPrivate,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Profile and settings saved successfully!'),
                ),
              ],
            ),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not save profile: ${e.toString().replaceAll('Exception: ', '')}',
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardDialogBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.logout, color: Color(0xFFEF4444)),
            const SizedBox(width: 10),
            Text(
              'Confirm Sign Out',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to log out? Your saved credentials and active session will be securely cleared.',
          style: TextStyle(color: _textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            child: Text(
              'Cancel',
              style: TextStyle(color: _textMuted),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Sign Out'),
            onPressed: () {
              Navigator.of(ctx).pop();
              if (widget.onLogout != null) {
                widget.onLogout!();
              } else {
                ApiService.logout();
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiService.currentUser;
    final screenWidth = MediaQuery.of(context).size.width;
    final orientation = MediaQuery.of(context).orientation;
    final isMobile = orientation == Orientation.portrait || screenWidth < 900;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 24,
        vertical: 18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Navigation Breadcrumb Header: Profile -> Settings
          _buildProfileBreadcrumbHeader(user),
          const SizedBox(height: 16),

          // User Profile Overview Card
          _buildUserProfileHeaderCard(user),
          const SizedBox(height: 20),

          // Settings Section Navigation Tabs / Pills
          _buildSettingsNavigationPills(),
          const SizedBox(height: 20),

          // Dynamic Active Settings Section Content
          if (_activeSection == 'profile') _buildAccountAndProfileSection(),
          if (_activeSection == 'customization')
            _buildAppCustomizationSection(),
          if (_activeSection == 'privacy') _buildPrivacyAndSecuritySection(),
          if (_activeSection == 'notifications') _buildNotificationsSection(),
          if (_activeSection == 'chat') _buildChatSettingsSection(),
          if (_activeSection == 'storage') _buildStorageAndDataSection(),
          if (_activeSection == 'about') _buildAboutAndAppInfoSection(),

          const SizedBox(height: 24),
          // Logout Option Tile
          _buildLogoutCard(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildProfileBreadcrumbHeader(UserModel user) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF06B6D4).withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person, color: Color(0xFF06B6D4), size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          'Profile',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: _textSecondary,
          ),
        ),
        Icon(Icons.chevron_right, color: _textMuted, size: 20),
        Text(
          'Settings',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: _textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildUserProfileHeaderCard(UserModel user) {
    return GlassContainer(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: const Color(
                  0xFF06B6D4,
                ).withValues(alpha: 0.25),
                backgroundImage: _getAvatarImageProvider(),
                onBackgroundImageError: _getAvatarImageProvider() == null
                    ? null
                    : (exception, stackTrace) {
                        debugPrint('Failed to load profile avatar: $exception');
                      },
                child: _getAvatarImageProvider() == null
                    ? Text(
                        user.displayName.isNotEmpty
                            ? user.displayName[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4),
                        ),
                      )
                    : null,
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: InkWell(
                  onTap: _pickAvatarFromDevice,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF0F172A),
                        width: 1.5,
                      ),
                    ),
                    child: const Icon(
                      Icons.camera_alt,
                      color: Colors.white,
                      size: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user.displayName,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.shield,
                            color: Color(0xFF10B981),
                            size: 11,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${user.safetyScore}%',
                            style: const TextStyle(
                              color: Color(0xFF10B981),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '@${user.username}',
                  style: const TextStyle(
                    color: Color(0xFF06B6D4),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  user.statusMessage.isNotEmpty
                      ? user.statusMessage
                      : 'Available',
                  style: TextStyle(color: _textMuted, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsNavigationPills() {
    final sections = [
      {
        'id': 'profile',
        'label': 'Account & Profile',
        'icon': Icons.person_outline,
      },
      {
        'id': 'customization',
        'label': 'App Customization',
        'icon': Icons.palette_outlined,
      },
      {
        'id': 'privacy',
        'label': 'Privacy & Security',
        'icon': Icons.lock_outline,
      },
      {
        'id': 'notifications',
        'label': 'Notifications',
        'icon': Icons.notifications_outlined,
      },
      {'id': 'chat', 'label': 'Chat Settings', 'icon': Icons.chat_outlined},
      {
        'id': 'storage',
        'label': 'Storage & Data',
        'icon': Icons.storage_outlined,
      },
      {'id': 'about', 'label': 'About & App Info', 'icon': Icons.info_outline},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: sections.map((sec) {
          final isSelected = _activeSection == sec['id'];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _activeSection = sec['id'] as String),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? _accentColor.withValues(alpha: _isLight ? 0.14 : 0.2)
                      : _subtleSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? _accentColor
                        : _subtleBorder,
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      sec['icon'] as IconData,
                      color: isSelected
                          ? _accentColor
                          : _textSecondary,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      sec['label'] as String,
                      style: TextStyle(
                        color: isSelected
                            ? (_isLight ? _accentColor : Colors.white)
                            : _textSecondary,
                        fontSize: 12.5,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ==========================================
  // SECTION 1: ACCOUNT AND PROFILE
  // ==========================================
  Widget _buildAccountAndProfileSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.manage_accounts,
                color: Color(0xFF06B6D4),
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Account and Profile',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.shield,
                      color: Color(0xFF10B981),
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Safety Score: ${ApiService.currentUser.safetyScore}%',
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Profile Picture Editor with Device File Picker
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _subtleTile,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _subtleBorder),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 450;
                final avatarWidget = Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF06B6D4),
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFF06B6D4,
                            ).withValues(alpha: 0.25),
                            blurRadius: 14,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: CircleAvatar(
                        radius: 44,
                        backgroundColor: const Color(
                          0xFF06B6D4,
                        ).withValues(alpha: 0.2),
                        backgroundImage: _getAvatarImageProvider(),
                        onBackgroundImageError:
                            _getAvatarImageProvider() == null
                            ? null
                            : (exception, stackTrace) {
                                debugPrint(
                                  'Failed to load profile avatar: $exception',
                                );
                              },
                        child: _getAvatarImageProvider() == null
                            ? Text(
                                _nameController.text.isNotEmpty
                                    ? _nameController.text[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF06B6D4),
                                ),
                              )
                            : null,
                      ),
                    ),
                    if (_isUploadingAvatar)
                      Positioned.fill(
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: Color(0xFF06B6D4),
                            ),
                          ),
                        ),
                      ),
                  ],
                );

                final detailsWidget = Column(
                  crossAxisAlignment: isNarrow
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Profile Picture & Avatar',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _pickedAvatarFilename != null
                          ? 'Selected: $_pickedAvatarFilename'
                          : (_avatarUrlController.text.isNotEmpty
                                ? 'Custom avatar active'
                                : 'No custom avatar. Displaying initials.'),
                      style: TextStyle(
                        color:
                            _avatarUrlController.text.isNotEmpty ||
                                _pickedAvatarBytes != null
                            ? const Color(0xFF10B981)
                            : _textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Upload a photo from your computer or phone',
                      style: TextStyle(color: _textMuted, fontSize: 11),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: isNarrow
                          ? WrapAlignment.center
                          : WrapAlignment.start,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF06B6D4),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(
                            Icons.file_upload_outlined,
                            size: 17,
                          ),
                          label: Text(
                            _avatarUrlController.text.isNotEmpty ||
                                    _pickedAvatarBytes != null
                                ? 'Change Avatar'
                                : 'Upload from Device',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: _isUploadingAvatar
                              ? null
                              : _pickAvatarFromDevice,
                        ),
                        if (_avatarUrlController.text.isNotEmpty ||
                            _pickedAvatarBytes != null)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFEF4444),
                              side: const BorderSide(color: Color(0xFFEF4444)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 16,
                              color: Color(0xFFEF4444),
                            ),
                            label: const Text(
                              'Remove',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                            onPressed: _isUploadingAvatar
                                ? null
                                : _removeAvatar,
                          ),
                      ],
                    ),
                  ],
                );

                if (isNarrow) {
                  return Column(
                    children: [
                      avatarWidget,
                      const SizedBox(height: 14),
                      detailsWidget,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    avatarWidget,
                    const SizedBox(width: 20),
                    Expanded(child: detailsWidget),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 18),

          // Fields: Display Name & Username
          TextField(
            controller: _nameController,
            style: TextStyle(color: _textPrimary),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Display Name',
              prefixIcon: Icon(Icons.badge, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 14),

          TextField(
            controller: _usernameController,
            style: TextStyle(color: _textPrimary),
            decoration: InputDecoration(
              labelText: 'Username (@handle)',
              prefixIcon: Icon(Icons.alternate_email, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 14),

          // Email & Phone
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(color: _textPrimary),
            decoration: InputDecoration(
              labelText: 'Email Address',
              prefixIcon: Icon(Icons.email_outlined, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 14),

          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            style: TextStyle(color: _textPrimary),
            decoration: InputDecoration(
              labelText: 'Phone Number',
              prefixIcon: Icon(Icons.phone_outlined, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 14),

          // Status message & Presets
          TextField(
            controller: _statusController,
            style: TextStyle(color: _textPrimary),
            decoration: InputDecoration(
              labelText: 'Status Message',
              prefixIcon: Icon(Icons.edit_note, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _quickStatusList.map((st) {
              final isSelected = _statusController.text == st;
              return ActionChip(
                label: Text(
                  st,
                  style: TextStyle(
                    fontSize: 11,
                    color: isSelected
                        ? _accentColor
                        : _textSecondary,
                  ),
                ),
                backgroundColor: isSelected
                    ? _accentColor.withValues(alpha: _isLight ? 0.14 : 0.2)
                    : _subtleSurface,
                side: BorderSide(
                  color: isSelected ? _accentColor : _subtleBorder,
                ),
                onPressed: () {
                  _statusController.text = st;
                  setState(() {});
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Bio
          TextField(
            controller: _bioController,
            maxLines: 3,
            style: TextStyle(color: _textPrimary),
            decoration: InputDecoration(
              labelText: 'Bio & About You',
              alignLabelWithHint: true,
              prefixIcon: Icon(Icons.info_outline, color: _textSecondary),
            ),
          ),
          const SizedBox(height: 20),

          // Save Profile Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save),
              label: Text(
                _isSaving ? 'Saving Changes...' : 'Save All Profile Settings',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              onPressed: _isSaving ? null : _saveProfile,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 2: APP CUSTOMIZATION
  // ==========================================
  Widget _buildAppCustomizationSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.palette,
                  color: Color(0xFF8B5CF6),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'App Customization',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Color Theme & Appearance Preferences',
                      style: TextStyle(color: _textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // --- COLOR THEME & APPEARANCE ---
          Row(
            children: [
              Icon(
                Icons.color_lens_outlined,
                color: _accentColor,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Color Theme & Appearance',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Select from curated light & dark palettes:',
            style: TextStyle(color: _textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _buildThemeCard(
                title: 'Obsidian Cyber',
                mode: AppThemeMode.obsidianCyber,
                primary: const Color(0xFF06B6D4),
                bg: const Color(0xFF090D16),
              ),
              _buildThemeCard(
                title: 'Royal Sapphire',
                mode: AppThemeMode.royalSapphire,
                primary: const Color(0xFF3B82F6),
                bg: const Color(0xFF0F172A),
              ),
              _buildThemeCard(
                title: 'Emerald Mint',
                mode: AppThemeMode.emeraldMint,
                primary: const Color(0xFF10B981),
                bg: const Color(0xFF062820),
              ),
              _buildThemeCard(
                title: 'Minimalist Light',
                mode: AppThemeMode.minimalLight,
                primary: const Color(0xFF2563EB),
                bg: const Color(0xFFF1F5F9),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _buildChatAppearanceControls(),
          const SizedBox(height: 24),

          // --- APP-WIDE FONT SIZE ---
          Row(
            children: [
              Icon(
                Icons.text_fields_rounded,
                color: _accentColor,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Font Size',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Adjust text throughout Whisper, including navigation, settings, dialogs, and calls.',
            style: TextStyle(color: _textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          _buildFontScaleControl(
            title: 'Global Font Size',
            notifier: AppTypography.globalScale,
            onChanged: AppTypography.setGlobalScale,
          ),
          const SizedBox(height: 22),

          // --- INDEPENDENT CHAT FONT SIZE ---
          Row(
            children: [
              Icon(
                Icons.chat_bubble_outline,
                color: _accentColor,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Chat Font Size',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Changes message bubbles only and stays independent of the global size.',
            style: TextStyle(color: _textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          _buildFontScaleControl(
            title: 'Message Text',
            notifier: AppTypography.chatScale,
            onChanged: AppTypography.setChatScale,
            isChatScale: true,
          ),
          const SizedBox(height: 24),

          // --- RESET APPEARANCE TO DEFAULTS ---
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _subtleTile,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _subtleBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.settings_backup_restore,
                  color: Color(0xFFF59E0B),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Reset Appearance to Defaults',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Restores the default theme and both font sizes',
                        style: TextStyle(color: _textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _subtleSurface,
                    foregroundColor: const Color(0xFFF59E0B),
                    side: const BorderSide(color: Color(0xFFF59E0B)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _resetAppearanceToDefault,
                  child: const Text(
                    'Reset Theme',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatAppearanceControls() {
    return ValueListenableBuilder<ChatAppearance>(
      valueListenable: AppAppearancePreferences.current,
      builder: (context, appearance, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  color: _accentColor,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  'Chat Appearance',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Default Wallpaper',
              style: TextStyle(
                color: _textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: ChatWallpaper.values.map((wallpaper) {
                final label = switch (wallpaper) {
                  ChatWallpaper.aurora => 'Aurora',
                  ChatWallpaper.ocean => 'Ocean',
                  ChatWallpaper.graphite => 'Graphite',
                  ChatWallpaper.dawn => 'Dawn',
                };
                return ChoiceChip(
                  label: Text(label),
                  selected: appearance.wallpaper == wallpaper,
                  onSelected: (_) => _saveAppearancePreference(
                    () => AppAppearancePreferences.setWallpaper(wallpaper),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            Text(
              'Message bubbles',
              style: TextStyle(
                color: _textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            Wrap(
              spacing: 8,
              children: MessageBubbleStyle.values.map((style) {
                final label = switch (style) {
                  MessageBubbleStyle.rounded => 'Rounded',
                  MessageBubbleStyle.soft => 'Soft',
                  MessageBubbleStyle.square => 'Minimal',
                };
                return ChoiceChip(
                  label: Text(label),
                  selected: appearance.bubbleStyle == style,
                  onSelected: (_) => _saveAppearancePreference(
                    () => AppAppearancePreferences.setBubbleStyle(style),
                  ),
                );
              }).toList(),
            ),
            Material(
              color: Colors.transparent,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Reduce motion',
                  style: TextStyle(color: _textPrimary),
                ),
                subtitle: Text(
                  'Use minimal animation throughout the app',
                  style: TextStyle(color: _textMuted, fontSize: 12),
                ),
                value: appearance.reducedMotion,
                activeThumbColor: _accentColor,
                onChanged: (enabled) => _saveAppearancePreference(
                  () => AppAppearancePreferences.setReducedMotion(enabled),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _saveAppearancePreference(Future<void> Function() save) async {
    try {
      await save();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save appearance setting: $error'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  Widget _buildFontScaleControl({
    required String title,
    required ValueListenable<double> notifier,
    required Future<void> Function(double) onChanged,
    bool isChatScale = false,
  }) {
    return ValueListenableBuilder<double>(
      valueListenable: notifier,
      builder: (context, scale, _) {
        final selectedPreset = AppTypography.presets
            .where((preset) => (preset.value - scale).abs() < 0.001)
            .firstOrNull
            ?.key;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _subtleTile,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _subtleBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${(scale * 100).round()}%',
                    style: TextStyle(
                      color: _accentColor,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: AppTypography.presets.map((preset) {
                  return ChoiceChip(
                    label: Text(preset.key),
                    selected: selectedPreset == preset.key,
                    onSelected: (_) => _saveFontScale(onChanged, preset.value),
                  );
                }).toList(),
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Decrease $title',
                    onPressed: scale <= AppTypography.minScale
                        ? null
                        : () => _saveFontScale(
                            onChanged,
                            scale - AppTypography.scaleStep,
                          ),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Expanded(
                    child: Slider(
                      min: AppTypography.minScale,
                      max: AppTypography.maxScale,
                      divisions: 17,
                      value: scale,
                      label: '${(scale * 100).round()}%',
                      onChanged: (value) => _saveFontScale(onChanged, value),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Increase $title',
                    onPressed: scale >= AppTypography.maxScale
                        ? null
                        : () => _saveFontScale(
                            onChanged,
                            scale + AppTypography.scaleStep,
                          ),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _isLight
                      ? const Color(0xFFF1F5F9)
                      : Colors.black.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: MediaQuery(
                  data: isChatScale
                      ? MediaQuery.of(context).copyWith(
                          textScaler: AppTypography.withScale(
                            MediaQuery.textScalerOf(context),
                            scale / AppTypography.globalScale.value,
                          ),
                        )
                      : MediaQuery.of(context),
                  child: Text(
                    isChatScale
                        ? 'A message preview at your selected size'
                        : 'A preview of your app-wide text',
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _saveFontScale(Future<void> Function(double) save, double scale) async {
    try {
      await save(scale);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save font size: $error'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  Widget _buildThemeCard({
    required String title,
    required AppThemeMode mode,
    required Color primary,
    required Color bg,
  }) {
    final isSelected = widget.currentThemeMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        widget.onThemeChanged(mode);
        ApiService.setThemeMode(mode);
      },
      child: Container(
        width: 135,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected
              ? (_isLight ? primary.withValues(alpha: 0.1) : const Color(0xFF1E293B))
              : _subtleTile,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? primary : _subtleBorder,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Container(
              height: 28,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: primary.withValues(alpha: 0.5)),
              ),
              child: Center(
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                color: isSelected ? _textPrimary : _textSecondary,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
            if (isSelected) ...[
              const SizedBox(height: 2),
              Icon(Icons.check, color: primary, size: 14),
            ],
          ],
        ),
      ),
    );
  }

  // ==========================================
  // SECTION 3: PRIVACY AND SECURITY
  // ==========================================
  Widget _buildPrivacyAndSecuritySection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shield_outlined, color: Color(0xFF10B981), size: 22),
              const SizedBox(width: 10),
              Text(
                'Privacy and Security',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Account Privacy Setting (Public vs Private Mode)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _subtleTile,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _subtleBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _isPrivate ? Icons.lock : Icons.public,
                      color: _isPrivate
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFF10B981),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Account Privacy Mode',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (_isPrivate
                                        ? const Color(0xFFFBBF24)
                                        : const Color(0xFF10B981))
                                    .withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  (_isPrivate
                                          ? const Color(0xFFFBBF24)
                                          : const Color(0xFF10B981))
                                      .withOpacity(0.4),
                            ),
                          ),
                          child: Text(
                            _isPrivate ? 'PRIVATE' : 'PUBLIC',
                            style: TextStyle(
                              color: _isPrivate
                                  ? const Color(0xFFFBBF24)
                                  : const Color(0xFF10B981),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch(
                          value: _isPrivate,
                          activeColor: const Color(0xFFFBBF24),
                          activeTrackColor: const Color(
                            0xFFFBBF24,
                          ).withOpacity(0.35),
                          inactiveThumbColor: const Color(0xFF10B981),
                          inactiveTrackColor: const Color(
                            0xFF10B981,
                          ).withOpacity(0.35),
                          onChanged: (val) => _setPrivacyMode(val),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _isPrivate
                      ? 'Private Account: Other users must complete a confirmation prompt ("Do you know this person?") before messaging you.'
                      : 'Public Account: Any user can search for your username and start chatting directly without requiring prior confirmation.',
                  style: TextStyle(color: _textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _setPrivacyMode(false),
                        child: Stack(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: !_isPrivate
                                    ? const Color(0xFF10B981).withOpacity(0.15)
                                    : _subtleSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: !_isPrivate
                                      ? const Color(0xFF10B981)
                                      : _subtleBorder,
                                  width: !_isPrivate ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.public,
                                    color: Color(0xFF10B981),
                                    size: 22,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Public Account',
                                    style: TextStyle(
                                      color: _textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Open Messaging',
                                    style: TextStyle(
                                      color: _textMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!_isPrivate)
                              const Positioned(
                                top: 6,
                                right: 6,
                                child: Icon(
                                  Icons.check_circle,
                                  color: Color(0xFF10B981),
                                  size: 16,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _setPrivacyMode(true),
                        child: Stack(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _isPrivate
                                    ? const Color(0xFFFBBF24).withOpacity(0.15)
                                    : _subtleSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _isPrivate
                                      ? const Color(0xFFFBBF24)
                                      : _subtleBorder,
                                  width: _isPrivate ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.lock,
                                    color: Color(0xFFFBBF24),
                                    size: 22,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Private Account',
                                    style: TextStyle(
                                      color: _textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Confirm First',
                                    style: TextStyle(
                                      color: _textMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_isPrivate)
                              const Positioned(
                                top: 6,
                                right: 6,
                                child: Icon(
                                  Icons.check_circle,
                                  color: Color(0xFFFBBF24),
                                  size: 16,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Security Audit Badge
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _subtleSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _subtleBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: Color(0xFF10B981),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Smart Safety Guardian Active',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Your safety score is ${ApiService.currentUser.safetyScore}%. Link protection and phishing interception are active.',
                        style: TextStyle(
                          color: _textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 4: NOTIFICATIONS
  // ==========================================
  Widget _buildNotificationsSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                color: _accentColor,
                size: 22,
              ),
              const SizedBox(width: 10),
              Text(
                'Notifications',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: Text(
              'Sound Alerts',
              style: TextStyle(color: _textPrimary, fontSize: 14),
            ),
            subtitle: Text(
              'Play sound for new incoming messages',
              style: TextStyle(color: _textMuted, fontSize: 11),
            ),
            value: _notifySound,
            activeColor: _accentColor,
            onChanged: (val) {
              setState(() => _notifySound = val);
              _setLocalBoolPref('pref_notify_sound', val);
            },
          ),
          Divider(color: _subtleBorder),
          SwitchListTile(
            title: Text(
              'Vibration',
              style: TextStyle(color: _textPrimary, fontSize: 14),
            ),
            subtitle: Text(
              'Vibrate on incoming messages and calls',
              style: TextStyle(color: _textMuted, fontSize: 11),
            ),
            value: _notifyVibrate,
            activeColor: _accentColor,
            onChanged: (val) {
              setState(() => _notifyVibrate = val);
              _setLocalBoolPref('pref_notify_vibrate', val);
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 5: CHAT SETTINGS
  // ==========================================
  Widget _buildChatSettingsSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.chat_bubble_outline,
                color: _accentColor,
                size: 22,
              ),
              const SizedBox(width: 10),
              Text(
                'Chat Settings',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: Text(
              'Send on Enter',
              style: TextStyle(color: _textPrimary, fontSize: 14),
            ),
            subtitle: Text(
              'Press Enter key to quickly send messages',
              style: TextStyle(color: _textMuted, fontSize: 11),
            ),
            value: _sendOnEnter,
            activeColor: _accentColor,
            onChanged: (val) {
              setState(() => _sendOnEnter = val);
              _setLocalBoolPref('pref_send_on_enter', val);
            },
          ),
          Divider(color: _subtleBorder),
          SwitchListTile(
            title: Text(
              'Auto-Download Media',
              style: TextStyle(color: _textPrimary, fontSize: 14),
            ),
            subtitle: Text(
              'Automatically load photos and voice messages',
              style: TextStyle(color: _textMuted, fontSize: 11),
            ),
            value: _autoDownloadMedia,
            activeColor: _accentColor,
            onChanged: (val) {
              setState(() => _autoDownloadMedia = val);
              _setLocalBoolPref('pref_auto_download_media', val);
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 6: STORAGE AND DATA
  // ==========================================
  Widget _buildStorageAndDataSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.storage_outlined, color: _accentColor, size: 22),
              const SizedBox(width: 10),
              Text(
                'Storage and Data',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _subtleSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _subtleBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.cached, color: Color(0xFF10B981), size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Temporary Cache',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Clear locally cached conversations and messages',
                        style: TextStyle(color: _textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isLight ? _accentColor : const Color(0xFF0F172A),
                    foregroundColor: _isLight ? Colors.white : _accentColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () async {
                    await OfflineSyncService.clearUserCache(
                      ApiService.currentUser.id,
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Cache cleared successfully!'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  },
                  child: const Text(
                    'Clear Cache',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 7: ABOUT AND APP INFORMATION
  // ==========================================
  Widget _buildAboutAndAppInfoSection() {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SoftwareLogoWidget(
                size: 32,
                iconSize: 18,
                borderRadius: 8,
                showShadow: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: ApiService.softwareNameNotifier,
                  builder: (context, name, _) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Next-Gen Cross-Platform Secure Chat Application',
                          style: TextStyle(color: _textMuted, fontSize: 11),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Divider(color: _subtleBorder),
          _buildInfoRow('Version', '1.0.0+1 (Production Release)'),
          _buildInfoRow(
            'Architecture',
            'Spring Boot 3 + Flutter Multiplatform',
          ),
          _buildInfoRow('Protocol', 'WebSocket / WebRTC End-to-End Signaling'),
          _buildInfoRow('Database', 'PostgreSQL / Cloudinary Media Storage'),
          _buildInfoRow('License', 'Confidential & Proprietary'),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(color: _textMuted, fontSize: 12),
          ),
          Text(
            value,
            style: TextStyle(
              color: _textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 8: LOGOUT
  // ==========================================
  Widget _buildLogoutCard() {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _confirmLogout,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFEF4444).withValues(alpha: 0.35),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.logout, color: Color(0xFFEF4444), size: 20),
            SizedBox(width: 10),
            Text(
              'Sign Out / Logout',
              style: TextStyle(
                color: Color(0xFFEF4444),
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
