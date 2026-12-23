import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'add_complaint_screen.dart';
import 'complaint_screens.dart';
import 'public_screens.dart';

/// Verified department account: read complaints about it and answer officially.
class DepartmentInboxScreen extends StatefulWidget {
  const DepartmentInboxScreen({super.key});
  @override
  State<DepartmentInboxScreen> createState() => _DepartmentInboxScreenState();
}

class _DepartmentInboxScreenState extends State<DepartmentInboxScreen> {
  bool _openOnly = true;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Department inbox')),
        body: Loader<(List<Map<String, dynamic>>, List<CompanyNotice>)>(
          load: () async => (await Api.inbox(), await Api.companyNotices(context.read<AppSession>().me?.departmentId ?? -1)),
          builder: (context, data) {
            final (all, asked) = data;
            final list = _openOnly ? all.where((x) => x['department_status'] != 'closed' || x['citizen_status'] == 'not_resolved').toList() : all;
            return PageBody(children: [
              const Notice('You can reply and add proof of your work. Complaints cannot be edited or deleted.'),
              for (final n in asked.where((n) => n.reply == null))
                NoticeCard(n, action: FilledButton(onPressed: () => showSheet<void>(context, title: 'Answer RexolveX', builder: (_) => AnswerForm(n.id)), child: const Text('Answer'))),
              Align(alignment: Alignment.centerLeft, child: FilterChip(label: const Text('Needs action'), selected: _openOnly, onSelected: (v) => setState(() => _openOnly = v))),
              const SizedBox(height: 10),
              if (list.isEmpty) const EmptyState(icon: AppIcons.inbox_outlined, title: 'Nothing to answer', body: 'New posts will appear here.'),
              for (final x in list)
                Panel(
                  onTap: () => showSheet<void>(context, title: x['title'], builder: (_) => _ReplyForm(x)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x['title'], style: context.t.titleMedium),
                    Text('${x['code']}. ${x['area']}, ${x['city']}. Filed ${niceDate(DateTime.parse(x['filed_at']))}', style: context.t.bodySmall),
                    const SizedBox(height: 10),
                    TwoSides(department: x['department_status'], citizen: x['citizen_status'], mine: false),
                    if ((x['replies'] as int) > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${x['replies']} official ${x['replies'] == 1 ? 'reply' : 'replies'}', style: context.t.bodySmall)),
                  ]),
                ),
            ]);
          },
        ),
      );
}

class _ReplyForm extends StatefulWidget {
  final Map<String, dynamic> x;
  const _ReplyForm(this.x);
  @override
  State<_ReplyForm> createState() => _ReplyFormState();
}

class _ReplyFormState extends State<_ReplyForm> {
  final _body = TextEditingController();
  String _status = 'responded';
  final _files = <dynamic>[];

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.x['description'], style: context.t.bodyLarge),
        const SizedBox(height: 8),
        Text('Filed on ${widget.x['portal']}${widget.x['ticket_no'] == null ? '' : ', reference ${widget.x['ticket_no']}'}', style: context.t.bodySmall),
        const Divider(height: 32),
        for (final e in const {'under_process': 'We are working on it', 'responded': 'This is our reply', 'closed': 'The work is done, close it'}.entries)
          ChoiceTile(e.value, selected: _status == e.key, onTap: () => setState(() => _status = e.key)),
        const SizedBox(height: 8),
        Field('Official reply', _body, lines: 4, maxLength: 3000),
        OutlinedButton.icon(
          onPressed: () async {
            final f = await chooseFiles(context);
            if (mounted) setState(() => _files.addAll(f));
          },
          icon: const Icon(AppIcons.add_photo_alternate_outlined),
          label: Text(_files.isEmpty ? 'Add proof of work' : '${plural(_files.length, 'file')} added'),
        ),
        const SizedBox(height: 10),
        BusyButton(
          label: 'Send official reply',
          onPressed: () async {
            final nav = Navigator.of(context);
            final ok = await attempt(context, () async {
              if (_body.text.trim().length < 5) throw const AppError('Write your reply first.');
              for (final f in _files) {
                await Api.uploadProof(widget.x['id'], f, kind: 'resolution');
              }
              _files.clear();
              await Api.reply(widget.x['id'], _body.text, _status);
            }, done: 'Reply sent to the citizen.');
            if (ok) nav.pop();
          },
        ),
      ]);
}

/// Saves the public answer of a company. Used by its account and by staff.
class AnswerForm extends StatefulWidget {
  final int id;
  const AnswerForm(this.id, {super.key});
  @override
  State<AnswerForm> createState() => _AnswerFormState();
}

class _AnswerFormState extends State<AnswerForm> {
  final _text = TextEditingController();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field('Answer of the company', _text, lines: 4, maxLength: 3000, helper: 'Everyone can read this. Write exactly what the company said.'),
        BusyButton(
          label: 'Publish answer',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => Api.answerNotice(widget.id, _text.text), done: 'The answer is public.')) nav.pop();
          },
        ),
      ]);
}
