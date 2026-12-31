import 'dart:io';

import 'package:feple/common/common.dart';
import 'package:feple/common/constant/timetable_colors.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/dart/extension/time_of_day_extension.dart';
import 'package:feple/model/my_timetable_entry.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// [TimetableEntryDialog]가 반환하는 결과 — 저장(entry 포함) 또는 삭제.
/// dynamic + 매직 스트링('delete') 대신 타입으로 구분한다.
sealed class TimetableEntryDialogResult {
  const TimetableEntryDialogResult();
}

class TimetableEntrySaved extends TimetableEntryDialogResult {
  final MyTimetableEntry entry;
  const TimetableEntrySaved(this.entry);
}

class TimetableEntryDeleted extends TimetableEntryDialogResult {
  const TimetableEntryDeleted();
}

class TimetableEntryDialog extends StatefulWidget {
  final List<String> stages;
  final MyTimetableEntry initial;
  final bool isEditing;

  const TimetableEntryDialog({
    super.key,
    required this.stages,
    required this.initial,
    required this.isEditing,
  });

  @override
  State<TimetableEntryDialog> createState() => _TimetableEntryDialogState();
}

class _TimetableEntryDialogState extends State<TimetableEntryDialog> {
  late final TextEditingController _labelCtrl;
  late String _stage;
  late TimeOfDay _start;
  late TimeOfDay _end;
  late Color _color; // UI-only: Color(entry.colorValue)로 초기화, 저장 시 toARGB32()

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.initial.label);
    _stage = widget.initial.stageName;
    _start = _parse(widget.initial.startTime);
    _end = _parse(widget.initial.endTime);
    _color = Color(widget.initial.colorValue);
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  TimeOfDay _parse(String t) {
    final parsed = parseHHmm(t);
    return TimeOfDay(hour: parsed.hour, minute: parsed.minute);
  }

  Future<void> _pickStartTime() async {
    final picked = await _showTimePicker(_start);
    if (picked != null && mounted) setState(() => _start = picked);
  }

  Future<void> _pickEndTime() async {
    final picked = await _showTimePicker(_end);
    if (picked != null && mounted) setState(() => _end = picked);
  }

  Future<TimeOfDay?> _showTimePicker(TimeOfDay initial) {
    if (Platform.isIOS) return _showCupertinoTimePicker(initial);
    return showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
  }

  Future<TimeOfDay?> _showCupertinoTimePicker(TimeOfDay initial) {
    var selected = initial;
    final now = DateTime.now();
    return showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (ctx) => Container(
        height: AppDimens.cupertinoPickerHeight,
        color: CupertinoColors.systemBackground.resolveFrom(ctx),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                CupertinoButton(
                  onPressed: () => Navigator.pop(ctx, selected),
                  child: Text('done'.tr()),
                ),
              ],
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                use24hFormat: true,
                initialDateTime:
                    DateTime(now.year, now.month, now.day, initial.hour, initial.minute),
                onDateTimeChanged: (dt) =>
                    selected = TimeOfDay(hour: dt.hour, minute: dt.minute),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _isValidTime => isValidMyScheduleTime(_start.toHHmm, _end.toHHmm);

  MyTimetableEntry get _result => MyTimetableEntry(
    id: widget.initial.id,
    stageName: _stage,
    label: _labelCtrl.text.trim(),
    startTime: _start.toHHmm,
    endTime: _end.toHHmm,
    colorValue: _color.toARGB32(),
  );

  Widget _buildDialogTitle(AbstractThemeColors colors) {
    return Text(
      widget.isEditing ? 'timetable_edit_entry'.tr() : 'timetable_add_entry'.tr(),
      style: TextStyle(
        fontSize: AppDimens.fontSizeXl,
        fontWeight: FontWeight.w700,
        color: colors.textTitle,
      ),
    );
  }

  Widget _buildDialogContent(AbstractThemeColors colors) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLabelField(colors),
          const SizedBox(height: AppDimens.space16),
          _buildStageDropdown(colors),
          const SizedBox(height: AppDimens.space16),
          _buildTimeRow(colors),
          _buildTimeNotice(colors),
          const SizedBox(height: AppDimens.space16),
          _buildColorPicker(colors),
        ],
      ),
    );
  }

  Widget _buildTimeNotice(AbstractThemeColors colors) {
    final (String key, Color color) notice;
    if (!_isValidTime) {
      notice = ('timetable_invalid_time_range', colors.error);
    } else if (endsNextDay(_start.toHHmm, _end.toHHmm)) {
      notice = ('timetable_ends_next_day', colors.textSecondary);
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        notice.$1.tr(),
        style: TextStyle(fontSize: AppDimens.fontSizeXs, color: notice.$2),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'timetable_delete_title'.tr(),
      content: 'timetable_delete_confirm'.tr(),
      confirmLabel: 'msg_delete'.tr(),
    );
    if (confirmed && context.mounted) {
      Navigator.pop(context, const TimetableEntryDeleted());
    }
  }

  List<Widget> _buildActions(AbstractThemeColors colors, bool valid) {
    return [
      if (widget.isEditing)
        TextButton(
          onPressed: () => _confirmDelete(context),
          child: Text('msg_delete'.tr(), style: TextStyle(color: colors.error)),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr(), style: TextStyle(color: colors.textSecondary)),
      ),
      FilledButton(
        onPressed: valid
            ? () => Navigator.pop(context, TimetableEntrySaved(_result))
            : null,
        style: FilledButton.styleFrom(
          backgroundColor: colors.activate,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
          ),
        ),
        child: Text(
          widget.isEditing ? 'photo_edit_action'.tr() : 'timetable_add'.tr(),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final valid = _labelCtrl.text.trim().isNotEmpty && _isValidTime;

    return AlertDialog.adaptive(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      title: _buildDialogTitle(colors),
      content: _buildDialogContent(colors),
      actions: _buildActions(colors, valid),
    );
  }

  Widget _buildLabelField(AbstractThemeColors colors) {
    return Semantics(
      label: 'timetable_entry_name_hint'.tr(),
      child: TextField(
        controller: _labelCtrl,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'timetable_entry_name_hint'.tr(),
          hintStyle: TextStyle(color: colors.textSecondary),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colors.listDivider),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colors.activate),
          ),
        ),
        style: TextStyle(color: colors.textTitle),
      ),
    );
  }

  Widget _buildStageDropdown(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label('timetable_stage'.tr()),
        const SizedBox(height: AppDimens.space6),
        DropdownMenu<String>(
          initialSelection: _stage,
          expandedInsets: EdgeInsets.zero,
          enableFilter: false,
          requestFocusOnTap: false,
          textStyle: TextStyle(
            color: colors.textTitle,
            fontSize: AppDimens.fontSizeMd,
          ),
          inputDecorationTheme: InputDecorationTheme(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimens.shapeInput),
              borderSide: BorderSide(color: colors.listDivider),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimens.shapeInput),
              borderSide: BorderSide(color: colors.listDivider),
            ),
          ),
          menuStyle: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(colors.surface),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppDimens.shapeDialog),
              ),
            ),
          ),
          dropdownMenuEntries: widget.stages
              .map(
                (stage) =>
                    DropdownMenuEntry<String>(value: stage, label: stage),
              )
              .toList(),
          onSelected: (stage) {
            if (stage != null) setState(() => _stage = stage);
          },
        ),
      ],
    );
  }

  Widget _buildTimeRow(AbstractThemeColors colors) {
    return Row(
      children: [
        Expanded(
          child: _TimeBtn(
            label: 'timetable_start'.tr(),
            time: _start,
            onTap: _pickStartTime,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            '–',
            style: TextStyle(
              color: colors.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: AppDimens.fontSizeXl,
            ),
          ),
        ),
        Expanded(
          child: _TimeBtn(
            label: 'timetable_end'.tr(),
            time: _end,
            onTap: _pickEndTime,
          ),
        ),
      ],
    );
  }

  Widget _buildColorPicker(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label('timetable_color'.tr()),
        const SizedBox(height: AppDimens.space8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: kUserScheduleColors.map((c) {
            final selected = c.toARGB32() == _color.toARGB32();
            return Semantics(
              label: 'select_color'.tr(),
              button: true,
              selected: selected,
              child: GestureDetector(
                onTap: () => setState(() => _color = c),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: colors.textTitle, width: 2.5)
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Text(
      text,
      style: TextStyle(
        fontSize: AppDimens.fontSizeXs,
        fontWeight: FontWeight.w600,
        color: colors.textSecondary,
      ),
    );
  }
}

class _TimeBtn extends StatelessWidget {
  final String label;
  final TimeOfDay time;
  final VoidCallback onTap;

  const _TimeBtn({
    required this.label,
    required this.time,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        const SizedBox(height: AppDimens.space4),
        GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: colors.backgroundMain,
              borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
              border: Border.all(color: colors.listDivider),
            ),
            child: Text(
              time.toHHmm,
              style: TextStyle(
                color: colors.textTitle,
                fontSize: AppDimens.fontSizeMd,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
