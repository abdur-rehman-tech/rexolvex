import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/letters.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/reports.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'complaint_screens.dart';
import 'department_screens.dart';
import 'public_screens.dart';

/// Admins see everything. Moderators see review, reports and the audit log.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppSession>().me;
    if (me == null || !me.isStaff) return Scaffold(appBar: AppBar(), body: const EmptyState(icon: AppIcons.lock_outline, title: 'Staff only', body: 'Your account cannot open this page.'));
    return Scaffold(
      appBar: AppBar(title: const Text('Admin panel')),
      body: Loader<(int, int, Map<int, DeptStat>)>(
        load: () async => ((await Api.toAsk()).length, (await Api.openFlags()).length, await Api.stats()),
        builder: (context, d) {
          final posts = d.$3.values.fold(0, (a, s) => a + s.total), solved = d.$3.values.fold(0, (a, s) => a + s.resolved);
          Widget row(IconData icon, String title, String note, Widget screen, {int badge = 0}) => Panel(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => push(context, screen),
                child: Row(children: [
                  Icon(icon, color: context.c.green),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: context.t.titleMedium), Text(note, style: context.t.bodySmall)])),
                  if (badge > 0) Tag('$badge', Tone.bad),
                  const SizedBox(width: 8),
                  Icon(AppIcons.chevron_right, color: context.c.muted),
                ]),
              );
          return PageBody(children: [
            NumberGrid([
              NumberTile('$posts', 'Posts'),
              NumberTile('${posts - solved}', 'Not solved', tone: Tone.bad),
              NumberTile('${d.$2}', 'Open reports', tone: d.$2 > 0 ? Tone.warn : Tone.plain),
            ]),
            row(AppIcons.campaign_outlined, 'Ask companies', 'Send posts to companies, remind, add answers', const AskCompaniesScreen(), badge: d.$1),
            row(AppIcons.table_rows_outlined, 'All data', 'Complaints by username or by company', const AdminDataScreen()),
            row(AppIcons.flag_outlined, 'Reported posts', 'Fake, abusive or with personal data', const FlagsScreen(), badge: d.$2),
            row(AppIcons.history, 'Audit log', 'Who changed what', const AuditScreen()),
            if (me.isAdmin) ...[
              const SectionTitle('Manage'),
              row(AppIcons.people_outline, 'Users', 'Roles, department accounts, suspensions', const UsersScreen()),
              row(AppIcons.apartment_outlined, 'Companies and departments', 'Reply times and next authority', const ListEditor(table: 'departments')),
              row(AppIcons.account_balance_outlined, 'Portals', 'Links and helplines', const ListEditor(table: 'portals')),
              row(AppIcons.category_outlined, 'Categories', 'Add, rename or hide', const ListEditor(table: 'categories')),
              const SectionTitle('Export', note: 'Report card without any citizen information'),
              const _Export(),
            ],
          ]);
        },
      ),
    );
  }
}

class _Export extends StatefulWidget {
  const _Export();
  @override
  State<_Export> createState() => _ExportState();
}

class _ExportState extends State<_Export> {
  int _days = 30;
  Future<void> _run(Future<void> Function(List<Department>, Map<int, DeptStat>, String) make) async {
    final s = context.read<AppSession>();
    await attempt(context, () async => make(s.departments, await Api.stats(from: daysAgo(_days)), periods[_days]!));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SelectField(
          label: 'Period',
          value: periods[_days],
          onTap: () async {
            final r = await pickOne(context, 'Period', [for (final e in periods.entries) Option(e.key, e.value)]);
            if (r != null) setState(() => _days = r.value);
          },
        ),
        Row(children: [
          Expanded(child: BusyButton(label: 'PDF', icon: AppIcons.picture_as_pdf_outlined, outlined: true, onPressed: () => _run(Reports.pdf))),
          const SizedBox(width: 10),
          Expanded(child: BusyButton(label: 'CSV', icon: AppIcons.table_chart_outlined, outlined: true, onPressed: () => _run(Reports.csv))),
        ]),
      ]);
}

/// Every complaint grouped by username or by company.
class AdminDataScreen extends StatefulWidget {
  const AdminDataScreen({super.key});
  @override
  State<AdminDataScreen> createState() => _AdminDataScreenState();
}

class _AdminDataScreenState extends State<AdminDataScreen> {
  String _by = 'user', _q = '';
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('All data')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'user', label: Text('By username')), ButtonSegment(value: 'company', label: Text('By company'))],
                selected: {_by},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _by = v.first),
              ),
              const SizedBox(height: 10),
              TextField(decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Search'), onChanged: (v) => setState(() => _q = v.toLowerCase().trim())),
            ]),
          ),
          Expanded(
            child: Loader<List<Map<String, dynamic>>>(
              key: ValueKey(_by),
              load: () => Api.groups(_by),
              builder: (context, all) {
                final list = all.where((g) => '${g['label']} ${g['note']}'.toLowerCase().contains(_q)).toList();
                return PageBody(children: [
                  if (list.isEmpty) const EmptyState(icon: AppIcons.search_off, title: 'Nothing found', body: 'No complaints match.'),
                  for (final g in list)
                    Panel(
                      padding: const EdgeInsets.all(14),
                      onTap: () => push(context, _GroupScreen('${g['label']}'.replaceAll('@', ''), user: _by == 'user' ? g['id'] : null, department: _by == 'user' ? null : int.parse(g['id']))),
                      child: Row(children: [
                        _by == 'user' ? Avatar('${g['label']}'.replaceAll('@', '')) : CompanyLogo(int.parse(g['id']), size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${g['label']}'.replaceAll('@', ''), style: context.t.titleMedium),
                            Text(g['note'], style: context.t.bodySmall, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 7),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              Tag('${g['total']} total', Tone.plain),
                              if (g['not_solved'] > 0) Tag('${g['not_solved']} not solved', Tone.bad),
                              if (g['solved'] > 0) Tag('${g['solved']} solved', Tone.good),
                              if (g['waiting'] > 0) Tag('${g['waiting']} without picture', Tone.warn),
                            ]),
                          ]),
                        ),
                        Icon(AppIcons.chevron_right, color: context.c.muted),
                      ]),
                    ),
                ]);
              },
            ),
          ),
        ]),
      );
}

class _GroupScreen extends StatelessWidget {
  final String title;
  final String? user;
  final int? department;
  const _GroupScreen(this.title, {this.user, this.department});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Loader<List<Complaint>>(
          load: () => Api.complaintsOf(user: user, department: department),
          builder: (context, list) => PageBody(children: [for (final c in list) ComplaintCard(c, mine: false, onTap: () => push(context, ComplaintScreen(id: c.id)))]),
        ),
      );
}

/// The main job of the team, in three lists: to ask, waiting, answered.
class AskCompaniesScreen extends StatefulWidget {
  const AskCompaniesScreen({super.key});
  @override
  State<AskCompaniesScreen> createState() => _AskCompaniesScreenState();
}

class _AskCompaniesScreenState extends State<AskCompaniesScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    return Scaffold(
      appBar: AppBar(title: const Text('Ask companies')),
      body: Loader<(List<(int, int, DateTime)>, List<CompanyNotice>)>(
        load: () async => (await Api.toAsk(), await Api.companyNotices()),
        builder: (context, d) {
          // Samples in the app are shown to visitors, but they are not real work for the team.
          final notices = d.$2.where((n) => !n.message.startsWith('Sample notice.')).toList();
          final waiting = notices.where((n) => n.reply == null).toList(), answered = notices.where((n) => n.reply != null).toList();
          return PageBody(children: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text('To ask (${d.$1.length})')),
                ButtonSegment(value: 1, label: Text('Waiting (${waiting.length})')),
                ButtonSegment(value: 2, label: Text('Answered (${answered.length})')),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
            const SizedBox(height: 16),
            if (_tab == 0) ...[
              if (d.$1.isEmpty)
                const EmptyState(icon: AppIcons.task_alt, title: 'No company to ask', body: 'When a user adds a real post, its company comes here. Sample posts are never sent to a company.'),
              for (final x in d.$1)
                Panel(
                  padding: const EdgeInsets.all(14),
                  onTap: () => push(context, AskCompanyScreen(department: s.department(x.$1))),
                  child: Row(children: [
                    CompanyLogo(x.$1),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.department(x.$1).shortName, style: context.t.titleMedium),
                        Text('${plural(x.$2, 'post')} not solved. Oldest complaint ${plural(daysBetween(x.$3, DateTime.now()), 'day')} ago', style: context.t.bodySmall),
                      ]),
                    ),
                    Icon(AppIcons.chevron_right, color: context.c.muted),
                  ]),
                ),
            ],
            if (_tab == 1) ...[
              if (waiting.isEmpty) const EmptyState(icon: AppIcons.hourglass_empty, title: 'Not waiting for anyone', body: 'After you ask a company, it stays here until it answers.'),
              for (final n in waiting)
                NoticeCard(n,
                    showCompany: true,
                    action: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FilledButton(onPressed: () => showSheet<void>(context, title: 'Answer from ${n.company}', builder: (_) => AnswerForm(n.id)), child: const Text('Add their answer')),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: n.canRemind ? () => push(context, AskCompanyScreen(department: s.department(n.departmentId), notice: n)) : null,
                        child: Text(n.canRemind ? 'Send a reminder' : 'Reminder opens after 3 days'),
                      ),
                      if (n.daysWaiting >= 14) ...[
                        const SizedBox(height: 10),
                        Text('No answer for two weeks. Users can now take it to ${s.nextAuthority(s.department(n.departmentId)).name} with the letter in their post.', style: context.t.bodySmall),
                      ],
                    ])),
            ],
            if (_tab == 2) ...[
              if (answered.isEmpty) const EmptyState(icon: AppIcons.mark_email_read_outlined, title: 'No answers yet', body: 'Answers you add are shown to everyone on the company page.'),
              for (final n in answered) NoticeCard(n, showCompany: true),
            ],
          ]);
        },
      ),
    );
  }
}

/// One company: check the message, send it from your own email, then make it public.
/// With [notice] it is a reminder for a message that was sent before.
class AskCompanyScreen extends StatefulWidget {
  final Department department;
  final CompanyNotice? notice;
  const AskCompanyScreen({super.key, required this.department, this.notice});
  @override
  State<AskCompanyScreen> createState() => _AskCompanyScreenState();
}

class _AskCompanyScreenState extends State<AskCompanyScreen> {
  final _text = TextEditingController();
  late final _email = TextEditingController(text: widget.department.contactEmail);
  @override
  void dispose() {
    _text.dispose();
    _email.dispose();
    super.dispose();
  }

  /// Opens Gmail or the email app with everything filled in. The admin's address book keeps the email.
  Future<void> _open({required bool gmail}) async {
    final d = widget.department, s = context.read<AppSession>();
    final to = _email.text.trim();
    if (!RegExp(r'^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$').hasMatch(to)) return toast(context, 'Write the email of the company first.');
    final subject = Uri.encodeComponent('${widget.notice == null ? '' : 'Reminder: '}Unsolved complaints about ${d.shortName}');
    final body = Uri.encodeComponent(_text.text), address = Uri.encodeComponent(to);
    await openLink(context, gmail ? 'https://mail.google.com/mail/?view=cm&fs=1&to=$address&su=$subject&body=$body' : 'mailto:$address?subject=$subject&body=$body');
    if (!mounted || to == d.contactEmail || !(s.me?.isAdmin ?? false)) return;
    if (await attempt(context, () => Api.saveRow('departments', d.id, {'contact_email': to}))) await s.load();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.department, n = widget.notice;
    return Scaffold(
      appBar: AppBar(title: Text(n == null ? 'Ask ${d.shortName}' : 'Remind ${d.shortName}')),
      body: Loader<bool>(
        load: () async {
          if (_text.text.isNotEmpty) return true;
          if (n != null) {
            _text.text = Letters.reminder(d, n);
            return true;
          }
          // Sample posts must never reach a real company.
          final open = (await Api.posts(sort: 'open', department: d.id)).where((p) => !p.isSample).toList();
          if (open.isNotEmpty) _text.text = Letters.company(d, open);
          return open.isNotEmpty;
        },
        builder: (context, ready) => !ready
            ? const PageBody(children: [EmptyState(icon: AppIcons.forum_outlined, title: 'No real posts to ask about', body: 'Sample posts are never sent to a company. When a user adds a real post, the message is prepared here.')])
            : PageBody(children: [
                Row(children: [
                  CompanyLogo(d.id, size: 52),
                  const SizedBox(width: 12),
                  Expanded(child: Text(d.name, style: context.t.titleLarge)),
                ]),
                const SectionTitle('1. Check the message', note: 'It is written from the posts. You can change it.'),
                Field('Message', _text, lines: 10, maxLength: 4000),
                const SectionTitle('2. Send it from your email', note: 'RexolveX does not send it for you.'),
                Field('Email of the company', _email, type: TextInputType.emailAddress, helper: d.website == null ? 'It is saved for next time.' : 'Find it on ${d.website}. It is saved for next time.'),
                FilledButton.icon(onPressed: () => _open(gmail: true), icon: const Icon(AppIcons.mail_outline, size: 20), label: const Text('Open in Gmail')),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => _open(gmail: false), child: const Text('Other email app'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _text.text));
                        toast(context, 'Message copied.');
                      },
                      child: const Text('Copy message'),
                    ),
                  ),
                ]),
                SectionTitle(n == null ? '3. Show everyone that you asked' : '3. Save the reminder', note: 'Do this only after you have sent the email.'),
                BusyButton(
                  label: n == null ? 'I sent it, make it public' : 'I sent the reminder',
                  icon: AppIcons.campaign_outlined,
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    final body = n == null ? 'Everyone will see that RexolveX asked ${d.shortName} today, and the users get a notification.' : 'The company page will show one more reminder.';
                    if (!await confirmDialog(context, 'Did you really send it?', body, 'Yes, it is sent')) return;
                    if (context.mounted && await attempt(context, () => n == null ? Api.sendNotice(d.id, _text.text) : Api.remindNotice(n.id), done: n == null ? 'Done. ${d.shortName} is now in Waiting.' : 'Reminder saved.')) nav.pop();
                  },
                ),
                const SizedBox(height: 14),
                Text('Next: when the company answers, open Waiting and add its answer. Everyone can then read it, and users can say if the problem is solved.', style: context.t.bodySmall),
              ]),
      ),
    );
  }
}

/// Posts reported by users. Five reports hide a post until someone checks it.
class FlagsScreen extends StatelessWidget {
  const FlagsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reported posts')),
        body: Loader<List<Map<String, dynamic>>>(
          load: Api.openFlags,
          builder: (context, flags) {
            final posts = <String, List<Map<String, dynamic>>>{};
            for (final f in flags) {
              posts.putIfAbsent(f['complaint_id'], () => []).add(f);
            }
            return PageBody(children: [
              if (posts.isEmpty) const EmptyState(icon: AppIcons.flag_outlined, title: 'No open reports', body: 'Posts reported by users appear here.'),
              for (final e in posts.entries)
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      Tag(plural(e.value.length, 'report'), Tone.bad),
                      if (e.value.first['complaints']['review_status'] == 'hidden') const Tag('Hidden now', Tone.warn),
                    ]),
                    const SizedBox(height: 10),
                    Text(e.value.first['complaints']['title'], style: context.t.titleMedium),
                    Text(e.value.first['complaints']['description'], maxLines: 5, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 8),
                    Text({for (final f in e.value) f['reason'] as String}.join('. '), style: context.t.bodySmall),
                    TextButton(onPressed: () => push(context, ComplaintScreen(id: e.key)), child: const Text('Open with pictures')),
                    ModerateButtons(e.key),
                  ]),
                ),
            ]);
          },
        ),
      );
}

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Audit log')),
        body: Loader<List<Map<String, dynamic>>>(
          load: Api.audit,
          builder: (context, list) => PageBody(children: [
            if (list.isEmpty) const EmptyState(icon: AppIcons.history, title: 'No entries yet', body: 'Every staff action is recorded here.'),
            for (final a in list) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${a['action']}: ${'${a['detail']}'.replaceAll(' by @', ' by ')}', style: context.t.bodyMedium),
                subtitle: Text('${a['actor_name'] ?? 'System'}, ${timeAgo(DateTime.parse(a['created_at']).toLocal())}', style: context.t.bodySmall),
              ),
              const Divider(),
            ],
          ]),
        ),
      );
}

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  String _q = '';
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Users')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Name or email, then press enter'), onSubmitted: (v) => setState(() => _q = v)),
          ),
          Expanded(
            child: Loader<List<Profile>>(
              key: ValueKey(_q),
              load: () => Api.users(_q),
              builder: (context, list) => PageBody(children: [
                if (list.isEmpty) const EmptyState(icon: AppIcons.person_search_outlined, title: 'No user found', body: 'Try another name or email.'),
                for (final u in list)
                  Panel(
                    padding: const EdgeInsets.all(14),
                    onTap: u.id == Api.uid ? null : () => showSheet<void>(context, title: u.username, builder: (_) => _UserForm(u)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(u.username, style: context.t.titleMedium),
                      Text('${u.name.isEmpty ? 'No name' : u.name}, ${u.email}', style: context.t.bodySmall),
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        Tag(_roles[u.role]!, u.role == 'citizen' ? Tone.plain : Tone.info),
                        Tag('Trust ${u.trust}', u.trust >= 40 ? Tone.good : Tone.warn),
                        if (u.suspended) const Tag('Blocked', Tone.bad),
                        if (u.id == Api.uid) const Tag('You', Tone.good),
                      ]),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      );
}

const _roles = {'citizen': 'Citizen', 'moderator': 'Moderator', 'admin': 'Admin', 'department': 'Official company account'};

class _UserForm extends StatefulWidget {
  final Profile u;
  const _UserForm(this.u);
  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  late String _role = widget.u.role;
  late int? _department = widget.u.departmentId;
  late bool _suspended = widget.u.suspended;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final e in _roles.entries) ChoiceTile(e.value, selected: _role == e.key, onTap: () => setState(() => _role = e.key)),
      if (_role == 'department') ...[
        const SizedBox(height: 6),
        SelectField(
          label: 'Department',
          value: _department == null ? null : s.department(_department!).name,
          helper: 'Check their official email or letter first.',
          onTap: () async {
            final r = await pickOne(context, 'Department', [for (final d in s.departments) Option(d.id, d.name, d.shortName)]);
            if (r != null) setState(() => _department = r.value);
          },
        ),
      ],
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Block this account'), value: _suspended, onChanged: (v) => setState(() => _suspended = v)),
      const SizedBox(height: 10),
      BusyButton(
        label: 'Save',
        onPressed: () async {
          final nav = Navigator.of(context);
          if (await attempt(context, () => Api.setUser(widget.u.id, _role, _department, _suspended), done: 'User updated.')) nav.pop();
        },
      ),
    ]);
  }
}

/// One editor for departments, portals and categories.
class ListEditor extends StatefulWidget {
  final String table;
  const ListEditor({super.key, required this.table});
  @override
  State<ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<ListEditor> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final s = context.watch<AppSession>();
    final (title, rows) = switch (table) {
      'departments' => ('Companies', [for (final d in s.departments) (d.name, d.responseDays == null ? 'No published reply time' : '${d.responseDays} days', d.active, d as Object)]),
      'portals' => ('Portals', [for (final p in s.portals) (p.name, p.url ?? 'No link', p.active, p as Object)]),
      _ => ('Categories', [for (final c in s.categories) (c.name, '', c.active, c as Object)]),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        TextButton.icon(onPressed: () => showSheet<void>(context, title: 'Add', builder: (_) => _RowForm(table, null)), icon: const Icon(AppIcons.add), label: const Text('Add')),
        const SizedBox(width: 8),
      ]),
      body: PageBody(children: [
        if (table == 'departments')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Search company'), onChanged: (v) => setState(() => _q = v.toLowerCase().trim())),
          ),
        for (final r in rows.where((r) => '${r.$1} ${r.$4 is Department ? (r.$4 as Department).shortName : ''}'.toLowerCase().contains(_q)))
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => showSheet<void>(context, title: 'Edit', builder: (_) => _RowForm(table, r.$4)),
            child: Row(children: [
              if (r.$4 is Department) ...[CompanyLogo((r.$4 as Department).id, size: 40), const SizedBox(width: 12)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: context.t.titleMedium),
                  if (r.$2.isNotEmpty) Text(r.$2, style: context.t.bodySmall, overflow: TextOverflow.ellipsis),
                ]),
              ),
              if (!r.$3) const Tag('Hidden', Tone.plain),
              Icon(AppIcons.edit_outlined, size: 20, color: context.c.muted),
            ]),
          ),
      ]),
    );
  }
}

class _RowForm extends StatefulWidget {
  final String table;
  final Object? row;
  const _RowForm(this.table, this.row);
  @override
  State<_RowForm> createState() => _RowFormState();
}

class _RowFormState extends State<_RowForm> {
  final _c = <String, TextEditingController>{};
  bool _active = true, _needsTicket = true, _isEscalation = false;
  int? _escalateTo, _id;
  String _icon = 'other';

  static const _fields = {
    'departments': {
      'name': 'Full name',
      'short_name': 'Short name',
      'sector': 'Sector',
      'description': 'Description',
      'website': 'Website',
      'helpline': 'Helpline',
      'contact_email': 'Complaints email',
      'response_days': 'Reply time in days (only if published)',
      'response_source': 'Link that proves the reply time',
    },
    'portals': {'name': 'Name', 'description': 'Description', 'url': 'Link', 'helpline': 'Helpline', 'ticket_example': 'Example reference number'},
    'categories': {'name': 'Name'},
  };

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    final values = switch (r) {
      Department d => {
          'name': d.name,
          'short_name': d.shortName,
          'sector': d.sector,
          'description': d.description,
          'website': d.website,
          'helpline': d.helpline,
          'contact_email': d.contactEmail,
          'response_days': d.responseDays?.toString(),
          'response_source': d.responseSource,
        },
      Portal p => {'name': p.name, 'description': p.description, 'url': p.url, 'helpline': p.helpline, 'ticket_example': p.ticketExample},
      Category c => {'name': c.name},
      _ => <String, String?>{},
    };
    for (final k in _fields[widget.table]!.keys) {
      _c[k] = TextEditingController(text: values[k]);
    }
    if (r is Department) {
      _id = r.id;
      _active = r.active;
      _escalateTo = r.escalateTo;
    } else if (r is Portal) {
      _id = r.id;
      _active = r.active;
      _needsTicket = r.needsTicket;
      _isEscalation = r.isEscalation;
    } else if (r is Category) {
      _id = r.id;
      _active = r.active;
      _icon = r.icon;
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final nav = Navigator.of(context), s = context.read<AppSession>();
    final ok = await attempt(context, () async {
      final v = <String, dynamic>{for (final e in _c.entries) e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim()};
      if (v['name'] == null) throw const AppError('Enter a name.');
      if (v.containsKey('description')) v['description'] ??= '';
      if (widget.table == 'departments') {
        if (v['short_name'] == null || v['sector'] == null) throw const AppError('Enter a short name and a sector.');
        if (v['response_days'] != null) {
          final n = int.tryParse(v['response_days']);
          if (n == null || n < 1 || n > 365) throw const AppError('Reply time must be a number from 1 to 365.');
          if (v['response_source'] == null || !'${v['response_source']}'.startsWith('http')) throw const AppError('Add the official link that proves this reply time.');
          v['response_days'] = n;
        }
        v['escalate_to'] = _escalateTo;
      }
      if (widget.table == 'portals') {
        v['kind'] = _needsTicket ? 'portal' : 'offline';
        v['is_escalation'] = _isEscalation;
      }
      if (widget.table == 'categories') v['icon'] = _icon;
      v['active'] = _active;
      await Api.saveRow(widget.table, _id, v);
    }, done: 'Saved.');
    if (ok) {
      await s.load();
      nav.pop();
    }
  }

  Future<void> _logo() async {
    final s = context.read<AppSession>();
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1000);
    if (file == null || !mounted) return;
    if (await attempt(context, () => Api.saveLogo(file, s.department(_id!)), done: 'Logo saved.')) await s.load();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.table == 'departments' && _id != null) ...[
        Row(children: [
          CompanyLogo(_id!, size: 64),
          const SizedBox(width: 14),
          Expanded(child: BusyButton(label: s.department(_id!).logo == null ? 'Add logo' : 'Change logo', outlined: true, onPressed: _logo)),
        ]),
        const SizedBox(height: 18),
      ],
      for (final e in _fields[widget.table]!.entries) Field(e.value, _c[e.key]!, type: e.key == 'response_days' ? TextInputType.number : null),
      if (widget.table == 'departments')
        SelectField(
          label: 'Next authority',
          value: _escalateTo == null ? null : s.portal(_escalateTo!).name,
          onTap: () async {
            final r = await pickOne(context, 'Next authority', [for (final p in s.portals.where((p) => p.isEscalation)) Option(p.id, p.name)]);
            if (r != null) setState(() => _escalateTo = r.value);
          },
        ),
      if (widget.table == 'portals') ...[
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Reference number is required'), value: _needsTicket, onChanged: (v) => setState(() => _needsTicket = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Can be used to escalate'), value: _isEscalation, onChanged: (v) => setState(() => _isEscalation = v)),
      ],
      if (widget.table == 'categories')
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in categoryIconKeys) ChoiceChip(label: Icon(categoryIcon(i), size: 22, semanticLabel: i), showCheckmark: false, selected: _icon == i, onSelected: (_) => setState(() => _icon = i)),
        ]),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Visible to citizens'), value: _active, onChanged: (v) => setState(() => _active = v)),
      const SizedBox(height: 10),
      BusyButton(label: 'Save', onPressed: _save),
    ]);
  }
}
