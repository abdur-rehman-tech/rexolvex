import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart';
import 'account_screens.dart';
import 'complaint_screens.dart';
import 'feed_screens.dart';

/// Opens the post form. A guest signs in first, then the form opens by itself.
Future<void> startPost(BuildContext context) async {
  final s = context.read<AppSession>();
  final nav = Navigator.of(context);
  if (s.me?.suspended ?? false) return toast(context, 'Your account is blocked, so you cannot post.');
  if (s.me != null) {
    nav.pushNamed(Routes.add);
    return;
  }
  s.postAfterSignIn = true;
  toast(context, 'Sign in first, then add your complaint.');
  await nav.pushNamed(Routes.signIn);
  if (Supabase.instance.client.auth.currentUser == null) s.postAfterSignIn = false;
}

/// Bottom bar with four tabs. The plus button lives on My posts.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppSession>();
    if (s.me != null && s.postAfterSignIn) {
      s.postAfterSignIn = false;
      _tab = 2;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startPost(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const tabs = [FeedScreen(isHome: true), TrendsScreen(), MyComplaintsScreen(), MoreScreen()];
    // Only the open tab shows its name. The others are icons, so the bar stays low.
    Widget item(int i, IconData icon, IconData active, String label) {
      final on = _tab == i;
      return Semantics(
        button: true,
        selected: on,
        label: label,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _tab = i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: on ? 16 : 14),
              decoration: BoxDecoration(color: on ? context.c.greenSoft : context.c.greenSoft.withOpacity(0), borderRadius: BorderRadius.circular(8)),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: ExcludeSemantics(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(on ? active : icon, color: on ? context.c.green : context.c.muted, size: 25),
                    if (on) ...[
                      const SizedBox(width: 8),
                      Text(label, maxLines: 1, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w800, color: context.c.green)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: tabs[_tab],
      floatingActionButton: _tab == 2 ? const _PlusButton() : null,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(color: context.c.card, border: Border(top: BorderSide(color: context.c.line))),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SizedBox(
                height: 56,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  item(0, AppIcons.home_outlined, AppIcons.home_rounded, 'Home'),
                  item(1, AppIcons.local_fire_department_outlined, AppIcons.local_fire_department, 'Trends'),
                  item(2, AppIcons.assignment_outlined, AppIcons.assignment, 'My posts'),
                  item(3, AppIcons.more_outlined, AppIcons.more_filled, 'More'),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round plus button. It pops in with a small turn, then sends out two soft rings.
class _PlusButton extends StatefulWidget {
  const _PlusButton();
  @override
  State<_PlusButton> createState() => _PlusButtonState();
}

class _PlusButtonState extends State<_PlusButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value > 0) return;
    MediaQuery.of(context).disableAnimations ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: const Icon(AppIcons.add_rounded, size: 34),
        builder: (context, icon) {
          final enter = const Interval(0, 0.28, curve: Curves.easeOutBack).transform(_c.value);
          Widget ring(double from) {
            final t = Interval(from, from + 0.4, curve: Curves.easeOut).transform(_c.value);
            return t <= 0 || t >= 1
                ? const SizedBox()
                : Transform.scale(
                    scale: 1 + t * 0.55,
                    child: Container(width: 62, height: 62, decoration: BoxDecoration(shape: BoxShape.circle, color: context.c.green.withOpacity(0.22 * (1 - t)))),
                  );
          }

          return Transform.scale(
            scale: enter,
            child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              ring(0.28),
              ring(0.6),
              SizedBox.square(
                dimension: 62,
                child: FloatingActionButton(
                  heroTag: null,
                  tooltip: 'Post a complaint',
                  shape: const CircleBorder(),
                  elevation: 3,
                  backgroundColor: context.c.green,
                  foregroundColor: context.c.onGreen,
                  onPressed: () => startPost(context),
                  child: Transform.rotate(angle: (enter - 1) * 1.57, child: icon),
                ),
              ),
            ]),
          );
        },
      );
}

/// Bell icon with the live unread count.
class NoticeBell extends StatefulWidget {
  const NoticeBell({super.key});
  @override
  State<NoticeBell> createState() => _NoticeBellState();
}

class _NoticeBellState extends State<NoticeBell> {
  late final _stream = Api.notices();
  @override
  Widget build(BuildContext context) => StreamBuilder<List<AppNotice>>(
        stream: _stream,
        builder: (context, snap) {
          final unread = (snap.data ?? const <AppNotice>[]).where((n) => !n.isRead).length;
          return IconButton(
            tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
            onPressed: () => Navigator.pushNamed(context, Routes.notices),
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), backgroundColor: context.c.red, child: const Icon(AppIcons.notifications_outlined)),
          );
        },
      );
}

class _AttentionRow extends StatelessWidget {
  final Complaint c;
  const _AttentionRow(this.c);
  @override
  Widget build(BuildContext context) {
    final (icon, tone, text) = c.review == 'pending'
        ? (AppIcons.add_photo_alternate_outlined, Tone.warn, 'Not public yet. Add a picture.')
        : c.needsConfirmation
            ? (AppIcons.help_outline, Tone.info, 'You got a reply. Is it solved?')
            : (AppIcons.schedule, Tone.bad, '${plural(-c.daysLeft!, 'day')} overdue. You can escalate now.');
    return Panel(
      padding: const EdgeInsets.all(14),
      onTap: () => push(context, ComplaintScreen(id: c.id)),
      child: Row(children: [
        Icon(icon, color: tone.fg(context.c)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.title, style: context.t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(text, style: context.t.bodyMedium?.copyWith(color: tone.fg(context.c))),
          ]),
        ),
        const SizedBox(width: 8),
        Icon(AppIcons.chevron_right, color: context.c.muted),
      ]),
    );
  }
}

class MyComplaintsScreen extends StatefulWidget {
  const MyComplaintsScreen({super.key});
  @override
  State<MyComplaintsScreen> createState() => _MyComplaintsScreenState();
}

class _MyComplaintsScreenState extends State<MyComplaintsScreen> {
  static const _states = {
    'overdue': 'Overdue',
    'no_reply': 'No reply yet',
    'confirm': 'Waiting for my answer',
    'review': 'Not public',
    'resolved': 'Resolved',
    'not_resolved': 'Not resolved',
  };
  String _q = '';
  String? _state;
  int? _department, _category;
  DateTimeRange? _range;

  bool _matches(Complaint c) {
    final state = switch (_state) {
      'overdue' => c.isOverdue,
      'no_reply' => c.noReply && c.review != 'rejected',
      'confirm' => c.needsConfirmation,
      'review' => c.review != 'approved',
      'resolved' => c.citizenStatus == 'resolved',
      'not_resolved' => c.citizenStatus == 'not_resolved',
      _ => true,
    };
    return state &&
        (_department == null || c.departmentId == _department) &&
        (_category == null || c.categoryId == _category) &&
        (_range == null || (!c.filedAt.isBefore(_range!.start) && !c.filedAt.isAfter(_range!.end))) &&
        '${c.code} ${c.ticketNo ?? ''} ${c.title}'.toLowerCase().contains(_q);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    if (s.me == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My posts')),
        body: PageBody(children: [
          EmptyState(icon: AppIcons.assignment_outlined, title: 'Your posts will be here', body: 'Sign in to post a complaint and follow it until it is solved.', action: 'Sign in', onAction: () => Navigator.pushNamed(context, Routes.signIn)),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('My posts')),
      body: Loader<List<Complaint>>(
        load: Api.myComplaints,
        builder: (context, all) {
          final list = all.where(_matches).toList();
          final attention = all.where((c) => c.review == 'pending' || c.isOverdue || c.needsConfirmation).toList();
          return PageBody(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
            if (all.isEmpty)
              EmptyState(
                  icon: AppIcons.assignment_outlined,
                  title: 'No complaints yet',
                  body: 'Press the plus button to add a complaint you already filed anywhere. You need its date and a screenshot or receipt.')
            else ...[
              NumberGrid([
                NumberTile('${all.length}', 'Total'),
                NumberTile('${all.where((c) => c.review != 'rejected' && c.citizenStatus != 'resolved').length}', 'Not solved', tone: Tone.bad),
                NumberTile('${all.where((c) => c.citizenStatus == 'resolved').length}', 'Solved', tone: Tone.good),
              ]),
              if (attention.isNotEmpty) ...[
                const SectionTitle('Needs your attention'),
                for (final c in attention.take(3)) _AttentionRow(c),
              ],
              const SectionTitle('All my posts'),
              TextField(
                decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Search title or reference number'),
                onChanged: (v) => setState(() => _q = v.toLowerCase().trim()),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 4, children: [
                FilterButton(
                    label: 'Status',
                    value: _states[_state],
                    onTap: () async {
                      final r = await pickOne(context, 'Status', [for (final e in _states.entries) Option(e.key, e.value)]);
                      if (r != null) setState(() => _state = r.value);
                    },
                    onClear: () => setState(() => _state = null)),
                FilterButton(
                    label: 'Company',
                    value: _department == null ? null : s.department(_department!).shortName,
                    onTap: () async {
                      final used = {for (final c in all) c.departmentId};
                      final r = await pickOne(context, 'Company', [for (final id in used) Option(id, s.department(id).name)]);
                      if (r != null) setState(() => _department = r.value);
                    },
                    onClear: () => setState(() => _department = null)),
                FilterButton(
                    label: 'Category',
                    value: _category == null ? null : s.category(_category!).name,
                    onTap: () async {
                      final used = {for (final c in all) c.categoryId};
                      final r = await pickOne(context, 'Category', [for (final id in used) Option(id, s.category(id).name)]);
                      if (r != null) setState(() => _category = r.value);
                    },
                    onClear: () => setState(() => _category = null)),
                FilterButton(
                    label: 'Filed date',
                    value: _range == null ? null : '${niceDate(_range!.start)} to ${niceDate(_range!.end)}',
                    onTap: () async {
                      final today = dayOnly(DateTime.now());
                      final r = await showDateRangePicker(context: context, firstDate: today.subtract(const Duration(days: 730)), lastDate: today, initialDateRange: _range);
                      if (r != null && mounted) setState(() => _range = r);
                    },
                    onClear: () => setState(() => _range = null)),
              ]),
              const SizedBox(height: 10),
              if (list.isEmpty) const EmptyState(icon: AppIcons.search_off, title: 'Nothing found', body: 'Try another word or remove a filter.'),
              for (final c in list) ComplaintCard(c, onTap: () => push(context, ComplaintScreen(id: c.id))),
            ],
          ]);
        },
      ),
    );
  }
}
