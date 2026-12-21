import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/error_snackbar.dart';
import '../../../models/worldview_model.dart';
import '../../../services/game_config/game_config_providers.dart';
import '../admin_ids.dart';

class AdminWorldviewEditor extends ConsumerStatefulWidget {
  const AdminWorldviewEditor({super.key});

  @override
  ConsumerState<AdminWorldviewEditor> createState() => _AdminWorldviewEditorState();
}

class _AdminWorldviewEditorState extends ConsumerState<AdminWorldviewEditor> {
  String? _selectedKey;
  bool _isSaving = false;

  final _titleController = TextEditingController();
  final _titleJaController = TextEditingController();
  final _judgmentController = TextEditingController();
  final _descController = TextEditingController();
  final _descJaController = TextEditingController();
  String _resultType = 'battle';

  @override
  void dispose() {
    _titleController.dispose();
    _titleJaController.dispose();
    _judgmentController.dispose();
    _descController.dispose();
    _descJaController.dispose();
    super.dispose();
  }

  void _loadWorldview(String key) {
    final config = ref.read(gameConfigProvider);
    final wv = config.worldviews[key];
    if (wv == null) return;
    setState(() => _selectedKey = key);
    _titleController.text = wv.title;
    _titleJaController.text = wv.titleJa ?? '';
    _judgmentController.text = wv.commonJudgment;
    _descController.text = wv.worldviewDescription;
    _descJaController.text = wv.worldviewDescriptionJa ?? '';
    _resultType = wv.resultType == 'survival' ? 'survival' : 'battle';
  }

  Future<void> _save() async {
    if (_selectedKey == null) return;
    setState(() => _isSaving = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await FirebaseFirestore.instance
          .collection(AppConstants.firestoreSystemConfig)
          .doc(AppConstants.firestoreGameConfig)
          .set({
        'worldviews': {
          _selectedKey!: {
            'worldviewKey': _selectedKey,
            'title': _titleController.text,
            'titleJa': _titleJaController.text,
            'commonJudgment': _judgmentController.text,
            'worldviewDescription': _descController.text,
            'worldviewDescriptionJa': _descJaController.text,
            'resultType': _resultType,
            'result_type': _resultType,
            // Written twice on purpose.
            //
            // functions/src/utils/prompt.ts assembles the AI prompt with
            //   worldview.common_judgment ?? worldview.commonJudgment
            //   worldview.worldview_description ?? worldview.worldviewDescription
            // - snake_case first. The seed data carries snake_case, so on every
            // seeded world the snake value won and the camelCase written here was
            // never read. The panel reported "saved", this screen redisplayed the
            // new text because the Dart model reads camelCase, and the AI went on
            // using the old wording indefinitely.
            //
            // Writing both keeps whichever the function prefers in step with what
            // was typed. Remove this only together with the ?? in prompt.ts.
            'common_judgment': _judgmentController.text,
            'worldview_description': _descController.text,
            'worldview_description_ja': _descJaController.text,
            // Preserve existing stats and statDescriptions
            'stats': ref.read(gameConfigProvider).worldviews[_selectedKey]?.stats ?? [],
            'statDescriptions': ref.read(gameConfigProvider).worldviews[_selectedKey]?.statDescriptions ?? {},
          },
        },
      }, SetOptions(merge: true));
      if (mounted) ErrorSnackbar.showSuccess(context, l10n.adminSaveSuccess);
    } catch (e) {
      if (mounted) ErrorSnackbar.showError(context, l10n.adminSaveError(e.toString()));
    }
    setState(() => _isSaving = false);
  }

  Future<void> _addWorldview() async {
    final l10n = AppLocalizations.of(context)!;
    final keyController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navyMid,
        title: Text(l10n.adminNewWorldview, style: AppTextStyles.headlineSmall),
        content: TextField(
          controller: keyController,
          style: AppTextStyles.bodySmall,
          decoration: InputDecoration(
            hintText: l10n.adminWorldviewKeyHint,
            hintStyle: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: AppColors.textMuted)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppColors.goldAccent)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel, style: AppTextStyles.labelMedium),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, keyController.text.trim()),
            child: Text(l10n.adminAdd, style: AppTextStyles.labelMedium.copyWith(color: AppColors.goldAccent)),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      try {
        if (await gameConfigHasId('worldviews', result)) {
          if (mounted) ErrorSnackbar.showError(context, l10n.adminIdExists(result));
          return;
        }
        await FirebaseFirestore.instance
            .collection(AppConstants.firestoreSystemConfig)
            .doc(AppConstants.firestoreGameConfig)
            .set({
          'worldviews': {
            result: {
              'worldviewKey': result,
              'title': result,
              'titleJa': '',
              'commonJudgment': '',
              'common_judgment': '',
              'worldviewDescription': '',
              'worldview_description': '',
              'worldviewDescriptionJa': '',
              'resultType': 'battle',
              'result_type': 'battle',
              'worldview_description_ja': '',
              // Seeded from the live default world rather than a literal list.
              //
              // This used to hardcode strength/intellect/skill/magic/art/life with
              // no statDescriptions. Those are legacy keys: every world actually in
              // the config uses wisdom/technology/artistry, so a newly created world
              // came out with a stat set no other world shares and with nothing
              // written under any of them on the race screen. There is no admin UI
              // for stats, so it could not be corrected afterwards either.
              'stats': _defaultStats(),
              'statDescriptions': _defaultStatDescriptions(),
            },
          },
        }, SetOptions(merge: true));
        if (mounted) {
          _loadWorldview(result);
        }
      } catch (e) {
        if (mounted) ErrorSnackbar.showError(context, l10n.adminSaveError(e.toString()));
      }
    }
  }

  /// Stats for a newly created world, taken from the live default world so a
  /// new world matches the ones already in the config. Falls back to the model's
  /// built-in default only if the config has not loaded.
  List<String> _defaultStats() {
    final fromConfig = ref
        .read(gameConfigProvider)
        .worldviews[AppConstants.defaultWorldviewKey]
        ?.stats;
    if (fromConfig != null && fromConfig.isNotEmpty) return fromConfig;
    return WorldviewModel.defaultWorldview().stats;
  }

  /// Descriptions for those stats, so the race screen is not blank under each
  /// one. Same source and same fallback as _defaultStats.
  Map<String, Map<String, String>> _defaultStatDescriptions() {
    final fromConfig = ref
        .read(gameConfigProvider)
        .worldviews[AppConstants.defaultWorldviewKey]
        ?.statDescriptions;
    if (fromConfig != null && fromConfig.isNotEmpty) return fromConfig;
    return WorldviewModel.defaultWorldview().statDescriptions;
  }

  Future<void> _deleteWorldview(String key) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navyMid,
        title: Text(l10n.adminDelete, style: AppTextStyles.headlineSmall),
        content: Text(l10n.adminDeleteConfirm, style: AppTextStyles.bodySmall),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel, style: AppTextStyles.labelMedium)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.adminDelete, style: AppTextStyles.labelMedium.copyWith(color: AppColors.defeatRed)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await FirebaseFirestore.instance
            .collection(AppConstants.firestoreSystemConfig)
            .doc(AppConstants.firestoreGameConfig)
            .update({'worldviews.$key': FieldValue.delete()});
        setState(() => _selectedKey = null);
      } catch (e) {
        if (mounted) ErrorSnackbar.showError(context, l10n.adminSaveError(e.toString()));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final config = ref.watch(gameConfigProvider);
    final worldviews = config.worldviews;

    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      appBar: AppBar(
        title: Text(l10n.adminWorldviews, style: AppTextStyles.headlineMedium),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: AppColors.goldAccent),
            onPressed: _addWorldview,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Row(
        children: [
          // Left: worldview list
          SizedBox(
            width: 160,
            // Material, not a coloured Container: that hid the selected row's
            // highlight and the tap ripple, which are painted on the Material behind.
            child: Material(
              color: AppColors.navyMid,
              child: ListView(
                // Sorted: the config's map comes back in another order after a
                // save, and the list jumped until the screen was reopened (B20).
                children: (worldviews.keys.toList()..sort()).map((key) {
                  final isSelected = key == _selectedKey;
                  return ListTile(
                    dense: true,
                    // A 160px column cannot afford ListTile's default 16px each
                    // side plus IconButton's 48px touch target - that is half
                    // the width gone to chrome, which is why long names wrapped
                    // to four lines. Text now gets the room; the delete button
                    // sits flush right.
                    contentPadding: const EdgeInsets.only(left: 10, right: 2),
                    horizontalTitleGap: 0,
                    minVerticalPadding: 8,
                    selected: isSelected,
                    selectedTileColor: AppColors.goldAccent.withValues(alpha: 0.1),
                    // Was the raw key, so the Japanese panel listed
                    // aces_high / feudal_japan / 1830_naval. The key stays as a
                    // subtitle: two worldviews can share a title (aces_high and
                    // aces_high_test), and it is the id used everywhere else.
                    title: Text(
                      worldviews[key]!.localizedTitle(locale),
                      style: AppTextStyles.labelSmall.copyWith(
                        color: isSelected ? AppColors.goldAccent : AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    subtitle: Text(
                      // Prefixed so the English key reads as an identifier
                      // rather than an untranslated label.
                      'ID: $key',
                      style: TextStyle(fontSize: 9, color: AppColors.textMuted),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.defeatRed),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      visualDensity: VisualDensity.compact,
                      splashRadius: 18,
                      onPressed: () => _deleteWorldview(key),
                    ),
                    onTap: () => _loadWorldview(key),
                  );
                }).toList(),
              ),
            ),
          ),
          // Right: editor form
          Expanded(
            child: _selectedKey == null
                ? Center(
                    child: Text(
                      l10n.adminSelectWorldview,
                      style: AppTextStyles.bodySmall,
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _AdminField(label: l10n.adminTitle, controller: _titleController),
                      _AdminField(label: l10n.adminTitleJa, controller: _titleJaController),
                      _AdminField(
                        label: l10n.adminCommonJudgment,
                        controller: _judgmentController,
                        maxLines: 24,
                      ),
                      // This prompt is sent to the AI. submitBattle appends a
                      // Japanese-output instruction for JA players, so Japanese
                      // written here reaches English players untranslated - the
                      // rule lived only in PROMPT_CONFIG_GUIDE.md, and the live
                      // prompts had already been written in Japanese.
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.info_outline,
                                size: 14, color: AppColors.goldAccent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l10n.adminPromptEnglishOnly,
                                style: AppTextStyles.labelSmall
                                    .copyWith(color: AppColors.textMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _AdminField(label: l10n.adminDescription, controller: _descController, maxLines: 16),
                      _AdminField(label: l10n.adminDescriptionJa, controller: _descJaController, maxLines: 16),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.adminResultType, style: AppTextStyles.labelLarge),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: _resultType,
                              // Fit the field's width: the longer label
                              // overflowed by 29 px on a phone (B20).
                              isExpanded: true,
                              dropdownColor: AppColors.navyMid,
                              style: AppTextStyles.bodySmall,
                              decoration: InputDecoration(
                                enabledBorder: OutlineInputBorder(
                                  borderSide: BorderSide(color: AppColors.textMuted),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderSide: BorderSide(color: AppColors.goldAccent),
                                ),
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: 'battle',
                                  child: Text(l10n.adminResultBattle, overflow: TextOverflow.ellipsis),
                                ),
                                DropdownMenuItem(
                                  value: 'survival',
                                  child: Text(l10n.adminResultSurvival, overflow: TextOverflow.ellipsis),
                                ),
                              ],
                              onChanged: (v) => setState(() => _resultType = v ?? 'battle'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.goldAccent,
                          foregroundColor: AppColors.inkBrown,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: _isSaving
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(l10n.adminSave, style: AppTextStyles.labelLarge.copyWith(color: AppColors.inkBrown)),
                      ),
                    ],
                  ),
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _AdminField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final int maxLines;

  const _AdminField({
    required this.label,
    required this.controller,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.labelSmall.copyWith(color: AppColors.textMuted, fontSize: 11)),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            maxLines: maxLines,
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.cardSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: AppColors.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: AppColors.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: AppColors.goldAccent),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }
}
