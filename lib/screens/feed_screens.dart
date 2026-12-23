import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart';
import 'admin_screens.dart';
import 'complaint_screens.dart';
import 'home_screens.dart';
import 'public_screens.dart';

/// Sends guests to the sign in page. Returns true when that happened.
bool needSignIn(BuildContext context) {
  if (context.read<AppSession>().me != null) return false;
  Navigator.pushNamed(context, Routes.signIn);
  return true;
}

/// The status of a post in one plain sentence.
(String, Tone, IconData) statusLine(Post p) => switch ((p.citizenStatus, p.departmentStatus)) {
      ('resolved', _) => (p.respondedOn == null ? 'Solved' : 'Solved. ${p.department} replied in ${plural(p.days, 'day')}', Tone.good, AppIcons.check_circle),
      ('partial', _) => ('Only partly solved', Tone.warn, AppIcons.timelapse),
      ('not_resolved', 'closed') => ('Not solved. ${p.department} says closed, ${p.username} says no', Tone.bad, AppIcons.cancel),
      ('not_resolved', _) => ('Not solved after ${plural(p.daysSinceFiled, 'day')}', Tone.bad, AppIcons.cancel),
      (_, 'closed') || (_, 'responded') => ('${p.department} replied. Waiting for ${p.username} to confirm', Tone.info, AppIcons.help),
      (_, 'under_process') => ('Not solved yet. ${p.department} says it is working on it', Tone.warn, AppIcons.timelapse),
      _ => ('Not solved yet. No reply for ${plural(p.days, 'day')}', Tone.bad, AppIcons.schedule),
    };

/// The main feed. Also used for one company or one username.
class FeedScreen extends StatefulWidget {
  final int? department;
  final String? username;
  final bool isHome;
  const FeedScreen({super.key, this.department, this.username, this.isHome = false});
  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  static const _sorts = {'new': 'Latest', 'top': 'Most liked', 'open': 'Not solved'};
  String _sort = 'new', _search = '';
  bool _searching = false;
  int? _city, _category, _department;

  @override
  void initState() {
    super.initState();
    _department = widget.department;
  }

  bool get _filtered => _sort != 'new' || _city != null || _category != null || _department != widget.department;

  void _clear() => setState(() {
        _sort = 'new';
        _city = _category = null;
        _department = widget.department;
      });

  void _openFilters(AppSession s) => showSheet<void>(
        context,
        title: 'Filter posts',
        builder: (_) => StatefulBuilder(builder: (sheet, redraw) {
          void set(VoidCallback change) {
            if (!mounted) return;
            setState(change);
            redraw(() {});
          }

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Filters(children: [
              for (final e in _sorts.entries) ChoiceChip(label: Text(e.value), showCheckmark: false, selected: _sort == e.key, onSelected: (_) => set(() => _sort = e.key)),
            ]),
            const SizedBox(height: 14),
            Filters(children: [
              if (widget.department == null)
                FilterButton(
                  label: 'Company',
                  value: _department == null ? null : s.department(_department!).shortName,
                  onTap: () async {
                    final r = await pickOne(sheet, 'Company', [for (final d in s.departments.where((d) => d.active)) Option(d.id, d.name, '${d.shortName}, ${d.sector}')]);
                    if (r != null && sheet.mounted) set(() => _department = r.value);
                  },
                  onClear: () => set(() => _department = null),
                ),
              categoryFilter(sheet, s, _category, (v) => set(() => _category = v)),
              cityFilter(sheet, s, _city, (v) => set(() => _city = v)),
            ]),
            const SizedBox(height: 22),
            FilledButton(onPressed: () => Navigator.pop(sheet), child: const Text('Show posts')),
          ]);
        }),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    final me = s.me;
    final title = widget.username != null
        ? const Text('User')
        : widget.department != null
            ? Text(s.department(widget.department!).shortName)
            : widget.isHome
                ? const Brand()
                : const Text('All posts');
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Company, username or problem', isDense: true),
                onSubmitted: (v) => setState(() => _search = v.trim()),
              )
            : title,
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? AppIcons.close : AppIcons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              _search = '';
            }),
          ),
          IconButton(
            tooltip: _filtered ? 'Filter posts, filter is on' : 'Filter posts',
            onPressed: () => _openFilters(s),
            icon: Badge(isLabelVisible: _filtered, smallSize: 9, backgroundColor: context.c.red, child: const Icon(AppIcons.tune)),
          ),
          if (widget.isHome && me != null) const NoticeBell(),
          const SizedBox(width: 6),
        ],
      ),
      body: Loader<(List<Post>, int, UserCard?)>(
        key: ValueKey((_sort, _search, _city, _category, _department)),
        load: () async {
          final posts = await Api.posts(sort: _sort, search: _search.isEmpty ? null : _search, username: widget.username, city: _city, category: _category, department: _department);
          return (posts, widget.isHome && (me?.isStaff ?? false) ? (await Api.openFlags()).length : 0, widget.username == null ? null : await Api.userCard(widget.username!));
        },
        builder: (context, data) {
          final (posts, queue, user) = data;
          return PageBody(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
            if (widget.isHome) ...[
              if (me?.suspended ?? false) const Notice('You can read everything, but you cannot post. Contact the RexolveX team.', title: 'Your account is blocked', tone: Tone.bad),
              if (queue > 0)
                Notice('${plural(queue, 'report')} from users to check.', title: 'Admin', icon: AppIcons.verified_user_outlined, action: 'Open admin panel', onAction: () => push(context, const AdminScreen())),
              if (me?.isDepartment ?? false)
                Notice('See and answer the complaints about your organisation.', title: 'Official account', icon: AppIcons.apartment_outlined, action: 'Open inbox', onAction: () => Navigator.pushNamed(context, Routes.inbox)),
            ],
            if (widget.username != null) _UserHeader(widget.username!, user, mine: me?.username == widget.username ? me : null),
            if (_search.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text('Results for "$_search"', style: context.t.titleMedium)),
            if (_filtered)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      [
                        if (_sort != 'new') _sorts[_sort]!,
                        if (_department != widget.department) s.department(_department!).shortName,
                        if (_category != null) s.category(_category!).name,
                        if (_city != null) s.city(_city!).name,
                      ].join(', '),
                      style: context.t.titleMedium,
                    ),
                  ),
                  TextButton(onPressed: _clear, child: const Text('Clear')),
                ]),
              ),
            if (posts.isEmpty) const EmptyState(icon: AppIcons.forum_outlined, title: 'No posts here yet', body: 'Try another filter, or be the first to post a complaint.'),
            for (final p in posts) PostCard(p),
            if (posts.any((p) => p.isSample)) const SampleNote(),
          ]);
        },
      ),
    );
  }
}

/// What people are talking about: the companies, then the posts with most likes and comments.
class TrendsScreen extends StatefulWidget {
  const TrendsScreen({super.key});
  @override
  State<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<TrendsScreen> {
  String? _city;

  static String _talk(Post p) => [if (p.likes > 0) plural(p.likes, 'like'), if (p.comments > 0) plural(p.comments, 'comment'), timeAgo(p.createdAt)].join(', ');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Trends'), actions: [
          TextButton.icon(onPressed: () => Navigator.pushNamed(context, Routes.map), icon: const Icon(AppIcons.location_on, size: 21), label: const Text('Map')),
          const SizedBox(width: 6),
        ]),
        body: Loader<(List<CompanyTrend>, List<Post>)>(
          load: () async => (await Api.topTrends(), await Api.posts(sort: 'top')),
          builder: (context, d) {
            final (companies, all) = d;
            if (all.isEmpty) {
              return const PageBody(children: [EmptyState(icon: AppIcons.forum_outlined, title: 'Nothing is trending yet', body: 'Posts with likes and comments show here.')]);
            }
            final cities = {for (final p in all) p.city}.toList();
            final posts = _city == null ? all : all.where((p) => p.city == _city).toList();
            return PageBody(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              SizedBox(
                height: 104,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: companies.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (context, i) => InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => push(context, FeedScreen(department: companies[i].departmentId)),
                    child: SizedBox(
                      width: 78,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        CompanyLogo(companies[i].departmentId, size: 60),
                        const SizedBox(height: 6),
                        Text(companies[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: context.c.ink)),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(_city == null ? 'People are talking about' : 'Talked about in $_city', style: context.t.titleLarge),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final c in [null, ...cities])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(c ?? 'All Pakistan'), showCheckmark: false, selected: _city == c, onSelected: (_) => setState(() => _city = c)),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              _lead(context, posts.first),
              for (final p in posts.skip(1).take(12)) _row(context, p),
              if (all.any((p) => p.isSample)) const SampleNote(),
            ]);
          },
        ),
      );

  Widget _company(BuildContext context, Post p) => Row(children: [
        CompanyLogo(p.departmentId, size: 24),
        const SizedBox(width: 7),
        Flexible(child: Text(p.department, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w800))),
        const SizedBox(width: 7),
        Text(p.city, style: context.t.bodySmall),
      ]);

  Widget _lead(BuildContext context, Post p) => Panel(
        padding: EdgeInsets.zero,
        onTap: () => push(context, PostScreen(id: p.id)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (p.photo != null) AspectRatio(aspectRatio: 1.9, child: StoredPhoto(p.photo!, width: double.infinity, height: double.infinity)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _company(context, p),
              const SizedBox(height: 7),
              Text(p.title, style: context.t.titleLarge),
              const SizedBox(height: 4),
              Text(_talk(p), style: context.t.bodySmall),
            ]),
          ),
        ]),
      );

  Widget _row(BuildContext context, Post p) => Panel(
        padding: const EdgeInsets.all(12),
        onTap: () => push(context, PostScreen(id: p.id)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _company(context, p),
                const SizedBox(height: 5),
                Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.titleMedium),
                const SizedBox(height: 3),
                Text(_talk(p), style: context.t.bodySmall),
              ]),
            ),
            if (p.photo != null) ...[
              const SizedBox(width: 12),
              StoredPhoto(p.photo!, width: 96, height: 76),
            ],
          ]),
      );
}

/// Top of a user page: picture, name and public numbers.
class _UserHeader extends StatelessWidget {
  final String username;
  final UserCard? user;
  final Profile? mine;
  const _UserHeader(this.username, this.user, {this.mine});
  @override
  Widget build(BuildContext context) {
    final u = user;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(children: [
        Avatar(username, size: 92, image: mine != null ? mine!.avatar : u?.avatar),
        const SizedBox(height: 10),
        Text(username, style: context.t.titleLarge?.copyWith(fontSize: 22)),
        if (u != null) Text('Joined ${niceDate(u.joined)}', style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
        if (mine != null) TextButton(onPressed: () => Navigator.pushNamed(context, Routes.profile), child: const Text('Edit profile')),
        const SizedBox(height: 14),
        if (u != null)
          NumberGrid([
            NumberTile('${u.posts}', 'Posts'),
            NumberTile('${u.solved}', 'Solved', tone: Tone.good),
            NumberTile('${u.posts - u.solved}', 'Not solved', tone: Tone.bad),
            NumberTile('${u.likes}', 'Likes received'),
            NumberTile('${u.comments}', 'Comments made'),
          ]),
      ]),
    );
  }
}

/// The journey of a complaint in three steps: complained, reply, solved.
class _Steps extends StatelessWidget {
  final Post p;
  const _Steps(this.p);
  @override
  Widget build(BuildContext context) {
    final replied = p.respondedOn != null || p.departmentStatus == 'responded' || p.departmentStatus == 'closed';
    final days = plural(p.days, 'day');
    final solved = p.citizenStatus == 'resolved';
    final (Tone, IconData, String, String) reply = replied
        ? p.departmentStatus == 'closed' && !solved
            ? (p.citizenStatus == 'not_resolved' ? Tone.warn : Tone.info, AppIcons.reply_rounded, 'Says closed', 'in $days')
            : (solved ? Tone.good : Tone.info, solved ? AppIcons.check_rounded : AppIcons.reply_rounded, 'Replied', 'in $days')
        : solved
            ? (Tone.plain, AppIcons.remove_rounded, 'No reply', 'on record')
            : p.departmentStatus == 'under_process'
                ? (Tone.warn, AppIcons.hourglass_top_rounded, 'Working on it', '$days so far')
                : (Tone.bad, AppIcons.schedule, 'No reply', days);
    final (Tone, IconData?, String, String) end = switch (p.citizenStatus) {
      'resolved' => (Tone.good, AppIcons.check_rounded, 'Solved', 'User confirmed'),
      'partial' => (Tone.warn, AppIcons.remove_rounded, 'Partly solved', 'User says'),
      'not_resolved' => (Tone.bad, AppIcons.close_rounded, 'Not solved', 'User says'),
      _ => (Tone.plain, null, 'Solved', replied ? 'Not confirmed' : 'Not yet'),
    };
    Widget line(Color? a, Color? b) => Expanded(
          child: a == null || b == null
              ? const SizedBox()
              : Container(height: 3, decoration: BoxDecoration(gradient: LinearGradient(colors: [a, b]))),
        );
    Widget step(Tone tone, IconData? icon, String title, String note, {Color? before, Color? after, Color? self}) {
      final color = icon == null ? context.c.line : tone.fg(context.c);
      final text = icon == null || tone == Tone.plain ? context.c.muted : (self ?? color);
      return Expanded(
        child: Column(children: [
          Row(children: [
            line(before, before == null ? null : color),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: icon == null ? null : color, shape: BoxShape.circle, border: icon == null ? Border.all(color: color, width: 3) : null),
              child: icon == null ? null : Icon(icon, size: 18, color: context.c.card),
            ),
            line(after == null ? null : color, after),
          ]),
          const SizedBox(height: 6),
          Text(title, textAlign: TextAlign.center, style: context.t.bodyMedium?.copyWith(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w800, color: text)),
          Text(note, textAlign: TextAlign.center, style: context.t.bodySmall?.copyWith(color: icon == null ? null : (tone == Tone.bad || tone == Tone.warn ? text : null))),
        ]),
      );
    }

    final middle = reply.$1.fg(context.c);
    return Semantics(
      label: 'Complained ${niceDate(p.filedAt)}. ${statusLine(p).$1}',
      child: ExcludeSemantics(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          step(Tone.good, AppIcons.check_rounded, 'Complained', niceDate(p.filedAt), after: context.c.green, self: context.c.ink),
          step(reply.$1, reply.$2, reply.$3, reply.$4, before: context.c.green, after: end.$2 == null ? context.c.line : middle),
          step(end.$1, end.$2, end.$3, end.$4, before: end.$2 == null ? context.c.line : middle),
        ]),
      ),
    );
  }
}

class PostCard extends StatelessWidget {
  final Post p;
  final bool full;
  const PostCard(this.p, {super.key, this.full = false});

  Future<void> _report(BuildContext context) async {
    if (needSignIn(context)) return;
    final r = await pickOne(context, 'What is wrong?', const [
      Option('Personal information is visible', 'Personal information is visible'),
      Option('Abusive or names a person', 'Abusive or names a person'),
      Option('Wrong company or place', 'Wrong company or place'),
      Option('Looks fake or duplicate', 'Looks fake or duplicate'),
    ]);
    if (r == null || !context.mounted) return;
    await attempt(context, () async {
      try {
        await Api.flag(p.id, r.value);
      } catch (e) {
        throw '$e'.contains('duplicate key') ? const AppError('You already reported this post.') : e;
      }
    }, done: 'Thank you. Our team will check it.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    void openCompany() => push(context, DepartmentScreen(department: s.department(p.departmentId)));
    final status = statusLine(p);
    final waiting = p.askedAt == null || p.answeredAt != null ? null : daysBetween(p.askedAt!, DateTime.now());
    return Panel(
      padding: EdgeInsets.zero,
      onTap: full ? null : () => push(context, PostScreen(id: p.id)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 0),
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => push(context, FeedScreen(username: p.username)),
                child: Row(children: [
                  Avatar(p.username, size: 40, image: p.avatar),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.isMine ? '${p.username} (you)' : p.username, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      Text('${timeAgo(p.createdAt)}, ${p.area}, ${p.city}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodySmall),
                    ]),
                  ),
                ]),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Post options',
              icon: Icon(AppIcons.more_horiz, color: context.c.muted),
              onSelected: (v) => switch (v) {
                'report' => _report(context),
                'remove' || 'block' => showSheet<void>(context, title: v == 'block' ? 'Remove post and block ${p.username}' : 'Remove this post', builder: (_) => ModerateForm(p.id, v)),
                _ => push(context, ComplaintScreen(id: p.id)),
              },
              itemBuilder: (_) => [
                if (p.isMine) const PopupMenuItem(value: 'open', child: Text('Update my complaint')) else const PopupMenuItem(value: 'report', child: Text('Report this post')),
                if (!p.isMine && (s.me?.isStaff ?? false)) ...const [
                  PopupMenuItem(value: 'remove', child: Text('Remove post')),
                  PopupMenuItem(value: 'block', child: Text('Remove and block user')),
                ],
              ],
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.title, style: context.t.titleMedium?.copyWith(fontSize: full ? 19 : 16.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            if (full) Text(p.body, style: context.t.bodyLarge) else ReadMore(p.body, style: context.t.bodyMedium!),
          ]),
        ),
        if (p.photo != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ClipRect(
              child: GestureDetector(
                onTap: () => push(context, !full ? PostScreen(id: p.id) : ImageViewer(child: StoredPhoto(p.photo!, fit: BoxFit.contain))),
                child: Semantics(image: true, label: 'Picture added to this post', child: full ? StoredPhoto(p.photo!, width: double.infinity, fit: BoxFit.fitWidth) : AspectRatio(aspectRatio: 1.75, child: StoredPhoto(p.photo!, width: double.infinity, height: double.infinity))),
              ),
            ),
          ),
        if (full)
          Padding(padding: const EdgeInsets.fromLTRB(8, 18, 8, 0), child: _Steps(p))
        else
          Container(
            margin: EdgeInsets.only(top: p.photo == null ? 10 : 0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            color: status.$2.bg(context.c),
            child: Row(children: [
              Icon(status.$3, size: 16, color: status.$2.fg(context.c)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  waiting == null ? status.$1 : '${status.$1}. We asked ${p.department}, ${waiting == 0 ? 'waiting for an answer' : 'no answer for ${plural(waiting, 'day')}'}',
                  style: context.t.bodySmall?.copyWith(color: status.$2.fg(context.c), fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
        if (full && p.askedAt != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 14, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(AppIcons.campaign_outlined, size: 19, color: context.c.green),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  p.answeredAt == null
                      ? 'RexolveX asked ${p.department} on ${niceDate(p.askedAt!)}. ${daysBetween(p.askedAt!, DateTime.now()) == 0 ? 'Waiting for an answer.' : 'No answer for ${plural(daysBetween(p.askedAt!, DateTime.now()), 'day')}.'}'
                      : 'RexolveX asked ${p.department}. It answered on ${niceDate(p.answeredAt!)}.',
                  style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ]),
          ),
        if (full) const Padding(padding: EdgeInsets.only(top: 14), child: Divider()),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 4, 5),
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openCompany,
                child: Row(children: [
                  CompanyLogo(p.departmentId, size: 34),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.department, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.titleMedium?.copyWith(height: 1.2, fontWeight: FontWeight.w800)),
                      Text(p.category, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodySmall?.copyWith(fontSize: 12, height: 1.3)),
                    ]),
                  ),
                ]),
              ),
            ),
            _Action(
              icon: p.iLike ? AppIcons.favorite : AppIcons.favorite_border,
              label: '${p.likes}',
              hint: '${plural(p.likes, 'like')}. ${p.iLike ? 'Remove like' : 'Like this post'}',
              active: p.iLike,
              onTap: () {
                if (!needSignIn(context)) attempt(context, () => Api.like(p.id, !p.iLike));
              },
            ),
            _Action(
              icon: AppIcons.chat_bubble_outline,
              label: '${p.comments}',
              hint: '${plural(p.comments, 'comment')}. Open the post',
              onTap: full ? null : () => push(context, PostScreen(id: p.id)),
            ),
            IconButton(
              tooltip: 'Share',
              icon: Icon(AppIcons.share_outlined, size: 21, color: context.c.muted),
              onPressed: () => Share.share('${p.isSample ? '[Sample] ' : ''}${p.username} about ${p.department}: ${p.title}. ${statusLine(p).$1}. (RexolveX ${p.code})'),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label, hint;
  final bool active;
  final VoidCallback? onTap;
  const _Action({required this.icon, required this.label, required this.hint, required this.onTap, this.active = false});
  @override
  Widget build(BuildContext context) {
    final color = active ? context.c.red : context.c.muted;
    return TextButton(
      style: TextButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(44, 44)),
      onPressed: onTap,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 21, color: color),
        const SizedBox(width: 5),
        Text(label, semanticsLabel: hint, style: context.t.bodyMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// One post with its comments. Official replies stand out.
class PostScreen extends StatefulWidget {
  final String id;
  const PostScreen({super.key, required this.id});
  @override
  State<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends State<PostScreen> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (needSignIn(context) || _text.text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    final ok = await attempt(context, () => Api.addComment(widget.id, _text.text));
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _text.clear();
      FocusScope.of(context).unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppSession>().me;
    return Scaffold(
      appBar: AppBar(title: const Text('Post')),
      body: Column(children: [
        Expanded(
          child: Loader<(List<Post>, List<PostComment>)>(
            load: () async => (await Api.posts(id: widget.id), await Api.comments(widget.id)),
            builder: (context, d) => PageBody(padding: const EdgeInsets.fromLTRB(12, 12, 12, 20), children: [
              if (d.$1.isEmpty)
                const EmptyState(icon: AppIcons.visibility_off_outlined, title: 'This post is not public', body: 'It has no picture yet, or it was hidden or removed.')
              else ...[
                PostCard(d.$1.first, full: true),
                SectionTitle(d.$2.isEmpty ? 'No comments yet' : 'Comments'),
                if (d.$2.isEmpty) Text('Know how to get this solved? Help by writing the first comment.', style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
                for (final m in d.$2) _CommentRow(m, canDelete: m.isMine || (!m.isOfficial && (me?.isStaff ?? false))),
              ],
            ]),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: context.c.card, border: Border(top: BorderSide(color: context.c.line))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    readOnly: me == null,
                    onTap: me == null ? () => needSignIn(context) : null,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: InputDecoration(hintText: me == null ? 'Sign in to comment' : 'Comment as ${me.username}', counterText: '', isDense: true),
                  ),
                ),
                IconButton(tooltip: 'Send comment', onPressed: _sending ? null : _send, icon: Icon(AppIcons.send, color: context.c.green)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _CommentRow extends StatelessWidget {
  final PostComment m;
  final bool canDelete;
  const _CommentRow(this.m, {required this.canDelete});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(m.author, size: 34, image: m.avatar),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
              decoration: BoxDecoration(
                color: m.isOfficial ? context.c.blueSoft : context.c.card,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: m.isOfficial ? context.c.blueSoft : context.c.line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  GestureDetector(
                    onTap: m.isOfficial ? null : () => push(context, FeedScreen(username: m.author)),
                    child: Text(m.author, style: context.t.titleMedium?.copyWith(fontSize: 14.5)),
                  ),
                  if (m.isOfficial) const Tag('Official reply', Tone.info),
                  Text(timeAgo(m.at), style: context.t.bodySmall),
                ]),
                const SizedBox(height: 3),
                Text(m.body, style: context.t.bodyMedium),
              ]),
            ),
          ),
          if (canDelete)
            IconButton(
              tooltip: 'Delete comment',
              icon: Icon(AppIcons.delete_outline, size: 20, color: context.c.muted),
              onPressed: () async {
                if (await confirmDialog(context, 'Delete this comment?', 'It cannot be brought back.', 'Delete', danger: true) && context.mounted) {
                  await attempt(context, () => Api.deleteComment(m.id), done: 'Comment deleted.');
                }
              },
            ),
        ]),
      );
}
