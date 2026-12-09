import 'package:flutter/services.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// One explicit edit; canceling never changes armed rules or saved preferences.
Future<RoomLiveOpenPolicy?> editRoomLiveOpenPolicy(
  BuildContext context, {
  required RoomLiveOpenPolicy policy,
  required List<StoreTag> tags,
}) => showAppDialog<RoomLiveOpenPolicy>(
  context: context,
  builder: (_) => _LivePolicyDialog(policy: policy, tags: tags),
);

class _LivePolicyDialog extends StatefulWidget {
  const new({required this.policy, required this.tags});
  final RoomLiveOpenPolicy policy;
  final List<StoreTag> tags;
  @override
  State<_LivePolicyDialog> createState() => _LivePolicyDialogState();
}

class _LivePolicyDialogState extends State<_LivePolicyDialog> {
  late RoomLiveOpenOrder _order = widget.policy.order;
  late final _keyword = TextEditingController(text: widget.policy.keyword);
  late final _hold = TextEditingController(text: '${widget.policy.hold.inSeconds}');
  late String _tag = widget.tags.any((tag) => tag.id == widget.policy.priorityTag) ? widget.policy.priorityTag : '';
  bool _invalidHold = false;

  @override
  void dispose() {
    _keyword.dispose();
    _hold.dispose();
    super.dispose();
  }

  void _save() {
    final seconds = int.tryParse(_hold.text.trim());
    if (seconds == null || seconds < 0 || seconds > 3600) {
      setState(() => _invalidHold = true);
      return;
    }
    Navigator.of(context)
        .pop(RoomLiveOpenPolicy(order: _order, keyword: _keyword.text.trim(), priorityTag: _tag, holdSeconds: seconds));
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: i18n('room_live_policy_title'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(i18n('room_live_policy_hint')),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final order in RoomLiveOpenOrder.values)
              ChoiceChip(
                key: ValueKey('live-policy-${order.name}'),
                label: Text(i18n('room_live_policy_${order.name}')),
                selected: _order == order,
                onSelected: (_) => setState(() => _order = order),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('live-policy-keyword'),
          controller: _keyword,
          maxLength: 100,
          decoration: InputDecoration(
            labelText: i18n('room_live_policy_keyword'),
            helperMaxLines: 8,
            helperText: i18n('room_live_policy_keyword_hint'),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('live-policy-tag'),
          initialValue: _tag,
          isExpanded: true,
          decoration: InputDecoration(labelText: i18n('room_live_policy_tag')),
          items: [
            DropdownMenuItem(value: '', child: Text(i18n('room_live_policy_no_tag'))),
            for (final tag in widget.tags)
              DropdownMenuItem(
                value: tag.id,
                child: Text(tag.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => setState(() => _tag = value ?? ''),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('live-policy-hold'),
          controller: _hold,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          onChanged: (_) => setState(() => _invalidHold = false),
          decoration: InputDecoration(
            labelText: i18n('room_live_policy_hold'),
            helperMaxLines: 8,
            errorMaxLines: 2,
            helperText: i18n('room_live_policy_hold_hint'),
            errorText: _invalidHold ? i18n('room_live_policy_hold_range') : null,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(i18n('cancel'))),
      TextButton(key: const ValueKey('live-policy-save'), onPressed: _save, child: Text(i18n('save'))),
    ],
  );
}
