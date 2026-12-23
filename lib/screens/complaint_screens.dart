import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/letters.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'add_complaint_screen.dart';

typedef _Data = (Complaint, List<TimelineEvent>, List<Proof>);

/// One complaint: status, next step, facts, files and full history.
class ComplaintScreen extends StatelessWidget {
  final String id;
  const ComplaintScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Complaint details')),
        body: Loader<_Data>(
          load: () async => (await Api.complaint(id), await Api.events(id), await Api.proofs(id)),
          builder: (context, d) => _body(context, d.$1, d.$2, d.$3),
        ),
      );

  Widget _body(BuildContext context, Complaint c, List<TimelineEvent> events, List<Proof> proofs) {
    final s = context.read<AppSession>();
    final dept = s.department(c.departmentId), portal = s.portal(c.portalId), city = s.city(c.cityId);
    final mine = c.userId == s.me?.id;
    final review = reviewLabel(c.review), clock = clockLabel(c);
    return PageBody(children: [
      Text('${c.code}, ${dept.shortName}', style: context.t.bodySmall),
      const SizedBox(height: 4),
      Text(c.title, style: context.t.headlineMedium?.copyWith(fontSize: 24)),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 6, children: [
        Tag(review.$1, review.$2),
        Tag(clock.$1, clock.$2),
        if (c.reopened > 0) Tag('Reopened ${c.reopened == 1 ? 'once' : '${c.reopened} times'}', Tone.bad),
      ]),
      const SizedBox(height: 14),
      TwoSides(department: c.departmentStatus, citizen: c.citizenStatus, mine: mine),
      if (!c.noReply || c.departmentStatus != 'awaiting')
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(c.departmentSource == 'official' ? 'Department status comes from its official account.' : 'Department status was reported by the citizen.', style: context.t.bodySmall),
        ),
      const SizedBox(height: 14),
      if (mine) ..._nextStep(context, s, c, dept, proofs),
      const SectionTitle('Details'),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(c.description, style: context.t.bodyLarge),
          const Divider(height: 28),
          _Fact('Department', dept.name),
          _Fact('Filed on', '${portal.name}, ${niceDate(c.filedAt)}'),
          if (c.ticketNo != null) _Fact('Reference number', c.ticketNo!, copy: true),
          _Fact('Place', '${c.area}, ${city.name}'),
          _Fact('Category', s.category(c.categoryId).name),
          if (c.dueOn != null) _Fact('Reply expected by', niceDate(c.dueOn!)),
          if (c.remindOn != null) _Fact('Your reminder', niceDate(c.remindOn!)),
          if (c.trackingUrl != null || portal.url != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => openLink(context, c.trackingUrl ?? portal.url!),
                icon: const Icon(AppIcons.open_in_new, size: 18),
                label: Text(c.trackingUrl != null ? 'Open tracking link' : 'Open ${portal.name}'),
              ),
            ),
        ]),
      ),
      SectionTitle('Files', note: c.showPhoto ? 'You chose to show your first picture in the post' : 'Private. Only you and the review team see them.', action: mine && c.review != 'rejected' ? 'Add' : null, onAction: () => _addFiles(context, c)),
      if (proofs.isEmpty) const Notice('Without a picture this post is not public.', tone: Tone.warn, icon: AppIcons.warning_amber_rounded) else ProofGrid(proofs),
      if (!mine && (s.me?.isStaff ?? false)) ...[
        const SectionTitle('Moderation'),
        Panel(child: ModerateButtons(c.id)),
      ],
      const SectionTitle('History'),
      Panel(child: Timeline(events)),
      if (mine && c.review != 'approved')
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.c.red),
          onPressed: () async {
            final nav = Navigator.of(context);
            final sure = await confirmDialog(context, 'Delete this complaint?', 'The complaint and its files will be removed. This cannot be undone.', 'Delete', danger: true);
            if (!sure) return;
            // Leave the page first, it would try to reload a deleted complaint.
            try {
              await Api.withdraw(c.id);
              nav.pop();
              s.changed();
            } catch (e) {
              if (context.mounted) toast(context, friendlyError(e));
            }
          },
          child: const Text('Delete complaint'),
        ),
    ]);
  }

  /// Shows only the one or two actions that make sense now.
  List<Widget> _nextStep(BuildContext context, AppSession s, Complaint c, Department dept, List<Proof> proofs) {
    if (c.review == 'rejected') {
      return [Notice(c.reviewNote ?? 'This post was removed.', title: 'Removed', tone: Tone.bad, icon: AppIcons.block)];
    }
    final next = s.nextAuthority(dept);
    return [
      if (c.review == 'hidden')
        const Notice('Several people reported it. Our team is checking it. You get a notification with the result.', title: 'Your post is hidden', tone: Tone.warn, icon: AppIcons.visibility_off_outlined),
      if (c.review == 'pending')
        Notice('Add a picture as proof and your post goes live.', title: 'Nobody can see this yet', tone: Tone.warn, icon: AppIcons.add_photo_alternate_outlined, action: 'Add picture', onAction: () => _addFiles(context, c)),
      if (c.needsConfirmation)
        Notice('Only your answer counts as resolved on RexolveX.', title: 'Is the problem really solved?', icon: AppIcons.help_outline, action: 'Answer now', onAction: () => _confirm(context, c))
      else if (c.isOverdue)
        Notice('${dept.shortName} did not reply in ${c.responseDays} days. The next authority is ${next.name}.',
            title: 'You can escalate now', tone: Tone.bad, icon: AppIcons.schedule, action: 'Prepare letter', onAction: () => push(context, EscalateScreen(complaint: c)))
      else if (c.citizenStatus == 'not_resolved' || c.citizenStatus == 'partial')
        Notice('The next authority for ${dept.shortName} is ${next.name}.',
            title: 'Take it further', tone: Tone.warn, icon: AppIcons.north_east, action: 'Prepare letter', onAction: () => push(context, EscalateScreen(complaint: c))),
      Wrap(spacing: 8, runSpacing: 8, children: [
        ActionChip(avatar: const Icon(AppIcons.mark_email_read_outlined, size: 18), label: const Text('Department replied'), onPressed: () => _report(context, c)),
        if (!c.needsConfirmation) ActionChip(avatar: const Icon(AppIcons.how_to_vote_outlined, size: 18), label: const Text('Is it solved?'), onPressed: () => _confirm(context, c)),
        ActionChip(avatar: const Icon(AppIcons.edit_calendar_outlined, size: 18), label: const Text('Note or reminder'), onPressed: () => _followUp(context, c, dept)),
        if (c.canEscalate) ActionChip(avatar: const Icon(AppIcons.north_east, size: 18), label: const Text('Escalate'), onPressed: () => push(context, EscalateScreen(complaint: c))),
        ActionChip(avatar: const Icon(AppIcons.share_outlined, size: 18), label: const Text('Share'), onPressed: () => _share(c, dept)),
      ]),
    ];
  }

  Future<void> _share(Complaint c, Department d) => Share.share(c.noReply
      ? 'My complaint to ${d.shortName} has had no reply for ${plural(c.daysOpen, 'day')}. I am tracking it on RexolveX (${c.code}).'
      : 'My complaint to ${d.shortName}: the department says "${departmentLabel(c.departmentStatus).$1}", I say "${citizenLabel(c.citizenStatus).$1}". Tracked on RexolveX (${c.code}).');

  Future<void> _addFiles(BuildContext context, Complaint c) async {
    final files = await chooseFiles(context);
    if (files.isEmpty || !context.mounted) return;
    await attempt(context, () async {
      for (final f in files) {
        await Api.uploadProof(c.id, f, kind: c.review == 'approved' ? 'followup' : 'proof');
      }
    }, done: 'File added.');
  }

  Future<void> _report(BuildContext context, Complaint c) => showSheet(context, title: 'What did the department do?', builder: (_) => _ReportForm(c));
  Future<void> _confirm(BuildContext context, Complaint c) => showSheet(context, title: 'Is the problem really solved?', builder: (_) => _ConfirmForm(c));
  Future<void> _followUp(BuildContext context, Complaint c, Department d) => showSheet(context, title: 'Note or reminder', builder: (_) => _FollowUpForm(c, d));
}

class _Fact extends StatelessWidget {
  final String name, value;
  final bool copy;
  const _Fact(this.name, this.value, {this.copy = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 118, child: Text(name, style: context.t.bodyMedium?.copyWith(color: context.c.muted))),
          Expanded(child: SelectableText(value, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
          if (copy)
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: value));
                toast(context, 'Copied.');
              },
              child: Padding(padding: const EdgeInsets.all(4), child: Icon(AppIcons.copy, size: 18, color: context.c.green, semanticLabel: 'Copy')),
            ),
        ]),
      );
}

class ProofGrid extends StatelessWidget {
  final List<Proof> proofs;
  const ProofGrid(this.proofs, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 10, runSpacing: 10, children: [for (final p in proofs) _ProofTile(p, key: ValueKey(p.id))]);
}

class _ProofTile extends StatefulWidget {
  final Proof proof;
  const _ProofTile(this.proof, {super.key});
  @override
  State<_ProofTile> createState() => _ProofTileState();
}

class _ProofTileState extends State<_ProofTile> {
  bool get _isDemo => widget.proof.path.startsWith('demo/');
  late final Future<String> _url = _isDemo ? Future.value(widget.proof.path) : Api.proofUrl(widget.proof.path);
  @override
  Widget build(BuildContext context) {
    final label = switch (widget.proof.kind) { 'resolution' => 'From department', 'followup' => 'Added later', _ => 'Proof' };
    Widget box(Widget child) => Container(width: 104, height: 104, color: context.c.greenSoft, alignment: Alignment.center, child: child);
    return FutureBuilder<String>(
      future: _url,
      builder: (context, snap) {
        final url = snap.data;
        return InkWell(
          onTap: url == null ? null : () => widget.proof.isVideo ? openLink(context, url) : push(context, ImageViewer(child: _isDemo ? StoredPhoto(url, fit: BoxFit.contain) : Image.network(url))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: url == null
                  ? box(snap.hasError ? const Icon(AppIcons.broken_image_outlined) : const CircularProgressIndicator(strokeWidth: 2))
                  : _isDemo
                      ? StoredPhoto(url, width: 104, height: 104)
                      : widget.proof.isVideo
                      ? box(Icon(AppIcons.play_circle_outline, size: 36, color: context.c.green))
                      : Image.network(url, width: 104, height: 104, fit: BoxFit.cover, errorBuilder: (_, __, ___) => box(const Icon(AppIcons.broken_image_outlined))),
            ),
            const SizedBox(height: 4),
            Text(label, style: context.t.bodySmall),
          ]),
        );
      },
    );
  }
}

/// Staff only. The database checks the role again.
class ModerateButtons extends StatelessWidget {
  final String id;
  const ModerateButtons(this.id, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: () => attempt(context, () => Api.moderate(id, 'keep'), done: 'The post stays public.'), child: const Text('Keep')),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: context.c.red),
          onPressed: () => showSheet<void>(context, title: 'Remove this post', builder: (_) => ModerateForm(id, 'remove')),
          child: const Text('Remove post'),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: context.c.red),
          onPressed: () => showSheet<void>(context, title: 'Remove post and block user', builder: (_) => ModerateForm(id, 'block')),
          child: const Text('Block user'),
        ),
      ]);
}

class ModerateForm extends StatefulWidget {
  final String id, action;
  const ModerateForm(this.id, this.action, {super.key});
  @override
  State<ModerateForm> createState() => _ModerateFormState();
}

class _ModerateFormState extends State<ModerateForm> {
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.action == 'block') const Notice('The user can still read posts, but cannot post, like, comment or report.', tone: Tone.warn),
        Field('Reason, sent to the user', _note, lines: 2, maxLength: 500),
        BusyButton(
          label: widget.action == 'block' ? 'Remove and block' : 'Remove post',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => Api.moderate(widget.id, widget.action, _note.text), done: widget.action == 'block' ? 'Post removed, user blocked.' : 'Post removed.')) nav.pop();
          },
        ),
      ]);
}

class ImageViewer extends StatelessWidget {
  final Widget child;
  const ImageViewer({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: InteractiveViewer(maxScale: 6, child: Center(child: child)),
      );
}

class Timeline extends StatelessWidget {
  final List<TimelineEvent> events;
  const Timeline(this.events, {super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (i, e) in events.indexed)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(children: [
                const SizedBox(height: 5),
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: switch (e.actor) { 'department' => context.c.blue, 'citizen' => context.c.green, _ => context.c.muted },
                    shape: BoxShape.circle,
                  ),
                ),
                if (i < events.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 4), color: context.c.line)),
              ]),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: i == events.length - 1 ? 0 : 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.message, style: context.t.bodyMedium),
                    const SizedBox(height: 2),
                    Text('${switch (e.actor) { 'department' => 'Official account', 'citizen' => 'Citizen', _ => 'RexolveX' }}, ${timeAgo(e.at)}', style: context.t.bodySmall),
                  ]),
                ),
              ),
            ]),
          ),
      ]);
}

/// Large tappable answer used in the forms below.
class ChoiceTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const ChoiceTile(this.label, {super.key, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: selected ? context.c.greenSoft : context.c.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4), side: BorderSide(color: selected ? context.c.green : context.c.line, width: selected ? 2 : 1)),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(selected ? AppIcons.check_circle : AppIcons.circle_outlined, color: selected ? context.c.green : context.c.muted),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label, style: context.t.titleMedium)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _ReportForm extends StatefulWidget {
  final Complaint c;
  const _ReportForm(this.c);
  @override
  State<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends State<_ReportForm> {
  String? _status;
  DateTime _on = dayOnly(DateTime.now());
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final e in const {'under_process': 'They say it is under process', 'responded': 'They replied or contacted me', 'closed': 'They marked it closed'}.entries)
          ChoiceTile(e.value, selected: _status == e.key, onTap: () => setState(() => _status = e.key)),
        const SizedBox(height: 8),
        SelectField(
          label: 'Date',
          value: niceDate(_on),
          icon: AppIcons.calendar_today_outlined,
          onTap: () async {
            final d = await pickDate(context, initial: _on, first: widget.c.filedAt);
            if (d != null) setState(() => _on = d);
          },
        ),
        Field('What did they say? (optional)', _note, lines: 3, maxLength: 1000),
        BusyButton(
          label: 'Save',
          onPressed: _status == null
              ? null
              : () async {
                  final nav = Navigator.of(context);
                  if (await attempt(context, () => Api.reportStatus(widget.c.id, _status!, _on, _note.text), done: 'Status updated.')) nav.pop();
                },
        ),
      ]);
}

class _ConfirmForm extends StatefulWidget {
  final Complaint c;
  const _ConfirmForm(this.c);
  @override
  State<_ConfirmForm> createState() => _ConfirmFormState();
}

class _ConfirmFormState extends State<_ConfirmForm> {
  String? _status;
  bool _contacted = false, _satisfied = false;
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final e in const {'resolved': 'Yes, it is solved', 'partial': 'Only partly', 'not_resolved': 'No, the problem is still there'}.entries)
          ChoiceTile(e.value, selected: _status == e.key, onTap: () => setState(() => _status = e.key)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('The department contacted me'), value: _contacted, onChanged: (v) => setState(() => _contacted = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('I am satisfied with their response'), value: _satisfied, onChanged: (v) => setState(() => _satisfied = v)),
        const SizedBox(height: 8),
        Field('Add a note (optional)', _note, lines: 2, maxLength: 1000),
        BusyButton(
          label: 'Save my answer',
          onPressed: _status == null
              ? null
              : () async {
                  final nav = Navigator.of(context);
                  if (await attempt(context, () => Api.confirm(widget.c.id, _status!, _contacted, _satisfied, _note.text), done: 'Your answer is saved.')) nav.pop();
                },
        ),
      ]);
}

class _FollowUpForm extends StatefulWidget {
  final Complaint c;
  final Department d;
  const _FollowUpForm(this.c, this.d);
  @override
  State<_FollowUpForm> createState() => _FollowUpFormState();
}

class _FollowUpFormState extends State<_FollowUpForm> {
  final _note = TextEditingController();
  DateTime? _remind;
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field('What happened?', _note, lines: 3, maxLength: 1000, hint: 'Example: Called 118, they said two more days'),
        SelectField(
          label: 'Remind me on (optional)',
          value: _remind == null ? null : niceDate(_remind!),
          icon: AppIcons.calendar_today_outlined,
          onTap: () async {
            final tomorrow = dayOnly(DateTime.now()).add(const Duration(days: 1));
            final d = await pickDate(context, initial: _remind ?? tomorrow, first: tomorrow, last: tomorrow.add(const Duration(days: 365)));
            if (d != null) setState(() => _remind = d);
          },
        ),
        BusyButton(
          label: 'Save',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => Api.followUp(widget.c.id, _note.text, _remind), done: 'Saved.')) nav.pop();
          },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => Share.share(Letters.followUp(c: widget.c, d: widget.d)),
          icon: const Icon(AppIcons.send_outlined, size: 20),
          label: const Text('Send a ready follow-up message'),
        ),
      ]);
}

/// Letter in English and Urdu, the link to the authority, and the new number.
class EscalateScreen extends StatefulWidget {
  final Complaint complaint;
  const EscalateScreen({super.key, required this.complaint});
  @override
  State<EscalateScreen> createState() => _EscalateScreenState();
}

class _EscalateScreenState extends State<EscalateScreen> {
  bool _urdu = false;
  late Portal _to;
  final _ticket = TextEditingController();
  DateTime _filed = dayOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    final s = context.read<AppSession>();
    _to = s.nextAuthority(s.department(widget.complaint.departmentId));
  }

  @override
  void dispose() {
    _ticket.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    final c = widget.complaint, d = s.department(c.departmentId);
    final make = _urdu ? Letters.urdu : Letters.english;
    final letter = make(c: c, d: d, filedOn: s.portal(c.portalId), to: _to, city: s.city(c.cityId), name: s.me?.name ?? '');
    return Scaffold(
      appBar: AppBar(title: const Text('Escalate')),
      body: PageBody(children: [
        if (c.noReply && c.daysLeft != null && c.daysLeft! >= 0)
          Notice('${d.shortName} still has ${plural(c.daysLeft!, 'day')} to reply. ${_to.name} may ask you to wait until ${niceDate(c.dueOn!)}.', tone: Tone.warn, icon: AppIcons.schedule),
        const SectionTitle('1. Choose the authority'),
        SelectField(
          label: 'Send to',
          value: _to.name,
          helper: _to.description,
          onTap: () async {
            final r = await pickOne(context, 'Send to', [for (final p in s.portals.where((p) => p.isEscalation && p.active)) Option(p, p.name, p.description)]);
            if (r != null) setState(() => _to = r.value);
          },
        ),
        const SectionTitle('2. Your letter', note: 'Made from the facts you entered. Read it before you send it.'),
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('English')), ButtonSegment(value: true, label: Text('اردو'))],
          selected: {_urdu},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _urdu = v.first),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Directionality(
            textDirection: _urdu ? TextDirection.rtl : TextDirection.ltr,
            child: SelectableText(letter, style: _urdu ? urduStyle(context, size: 15) : context.t.bodyMedium),
          ),
        ),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: letter));
                toast(context, 'Letter copied.');
              },
              icon: const Icon(AppIcons.copy, size: 19),
              label: const Text('Copy'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: () => Share.share(letter), icon: const Icon(AppIcons.share_outlined, size: 19), label: const Text('Share'))),
        ]),
        SectionTitle('3. File it on ${_to.name}', note: 'RexolveX does not send it for you.'),
        if (_to.url != null) FilledButton.icon(onPressed: () => openLink(context, _to.url!), icon: const Icon(AppIcons.open_in_new, size: 19), label: Text('Open ${_to.name}')),
        if (_to.helpline != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(onPressed: () => openLink(context, 'tel:${_to.helpline}'), icon: const Icon(AppIcons.call_outlined, size: 19), label: Text('Call ${_to.helpline}')),
          ),
        const SectionTitle('4. Save the new number'),
        Field('New reference number (optional)', _ticket),
        SelectField(
          label: 'Date you escalated',
          value: niceDate(_filed),
          icon: AppIcons.calendar_today_outlined,
          onTap: () async {
            final r = await pickDate(context, initial: _filed, first: c.filedAt);
            if (r != null) setState(() => _filed = r);
          },
        ),
        BusyButton(
          label: 'Save escalation',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => Api.escalate(c.id, _to.id, _ticket.text, _filed), done: 'Escalation added to your history.')) nav.pop();
          },
        ),
      ]),
    );
  }
}
