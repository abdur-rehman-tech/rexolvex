import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart';
import 'account_screens.dart';
import 'feed_screens.dart';

const periods = {30: 'Last 30 days', 90: 'Last 3 months', 180: 'Last 6 months', 365: 'Last 12 months'};
DateTime daysAgo(int d) => dayOnly(DateTime.now()).subtract(Duration(days: d));

/// One quiet line at the end of a page while sample posts are in the app.
class SampleNote extends StatelessWidget {
  const SampleNote({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text('Preview version with sample posts.', textAlign: TextAlign.center, style: context.t.bodySmall),
      );
}

/// The same line, shown only when the database has sample posts.
class SampleCheck extends StatefulWidget {
  const SampleCheck({super.key});
  @override
  State<SampleCheck> createState() => _SampleCheckState();
}

class _SampleCheckState extends State<SampleCheck> {
  late final Future<bool> _sample = Api.posts().then((x) => x.any((c) => c.isSample), onError: (_) => false);
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(future: _sample, builder: (_, snap) => snap.data == true ? const SampleNote() : const SizedBox.shrink());
}

/// One question from RexolveX to a company, with the answer when there is one.
class NoticeCard extends StatelessWidget {
  final CompanyNotice n;
  final bool showCompany;
  final Widget? action;
  const NoticeCard(this.n, {super.key, this.showCompany = false, this.action});
  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${showCompany ? '${n.company}: ' : ''}asked about ${plural(n.openPosts, 'unsolved post')}', style: context.t.titleMedium),
          Text('On ${niceDate(n.sentAt)}${n.reminders == 0 ? '' : '. ${plural(n.reminders, 'reminder')} sent'}', style: context.t.bodySmall),
          const SizedBox(height: 10),
          if (n.reply == null)
            n.daysWaiting == 0 ? const Tag('Asked today', Tone.warn) : Tag('No answer for ${plural(n.daysWaiting, 'day')}', Tone.bad)
          else ...[
            Tag(n.daysWaiting == 0 ? 'Answered the same day' : 'Answered after ${plural(n.daysWaiting, 'day')}', Tone.good),
            const SizedBox(height: 8),
            Text(n.reply!, style: context.t.bodyLarge),
          ],
          if (action != null) Padding(padding: const EdgeInsets.only(top: 10), child: action),
        ]),
      );
}

enum Sort {
  complaints('Most complaints'),
  notResolved('Most not resolved'),
  overdue('Highest overdue share'),
  fastest('Fastest reply'),
  resolved('Best resolved rate'),
  improved('Most improved');

  final String label;
  const Sort(this.label);
  bool get isRate => index > 1;
}

/// The public report card. Rates appear only with enough posts.
class ReportCardScreen extends StatefulWidget {
  const ReportCardScreen({super.key});
  @override
  State<ReportCardScreen> createState() => _ReportCardScreenState();
}

class _ReportCardScreenState extends State<ReportCardScreen> {
  Sort _sort = Sort.complaints;
  int? _city, _category, _days;
  String? _province, _sector;

  Future<(Map<int, DeptStat>, Map<int, DeptStat>, List<MonthPoint>, List<RedListRow>)> _load() async {
    final improved = _sort == Sort.improved, span = _days ?? 90;
    Future<Map<int, DeptStat>> get(DateTime? from, DateTime? to) => Api.stats(from: from, to: to, city: _city, category: _category, province: _province);
    final now = get(improved ? daysAgo(span) : (_days == null ? null : daysAgo(_days!)), null);
    final before = improved ? await get(daysAgo(span * 2), daysAgo(span + 1)) : <int, DeptStat>{};
    return (await now, before, await Api.trend(), await Api.redList());
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    return Scaffold(
      appBar: AppBar(title: const Text('Report card'), actions: [
        IconButton(tooltip: 'Compare two companies', onPressed: () => Navigator.pushNamed(context, Routes.compare), icon: const Icon(AppIcons.compare_arrows)),
        IconButton(tooltip: 'How we count', onPressed: () => push(context, const HowWeCountScreen()), icon: const Icon(AppIcons.info_outline)),
      ]),
      body: Loader<(Map<int, DeptStat>, Map<int, DeptStat>, List<MonthPoint>, List<RedListRow>)>(
        key: ValueKey((_sort == Sort.improved, _city, _category, _days, _province)),
        load: _load,
        builder: (context, data) {
          final (stats, before, trend, red) = data;
          final all = [for (final d in s.departments) if (_sector == null || d.sector == _sector) if (stats[d.id] != null) (d, stats[d.id]!)];
          bool enough(DeptStat x) => switch (_sort) {
                Sort.complaints || Sort.notResolved => true,
                Sort.overdue => x.total >= Config.minimumSample,
                Sort.fastest => x.replied >= Config.minimumSample,
                Sort.resolved => x.confirmed >= Config.minimumSample,
                Sort.improved => x.confirmed >= Config.minimumSample && (before[x.departmentId]?.confirmed ?? 0) >= Config.minimumSample,
              };
          double change(DeptStat x) => x.resolvedRate - (before[x.departmentId]?.resolvedRate ?? 0);
          num score(DeptStat x) => switch (_sort) {
                Sort.complaints => x.total,
                Sort.notResolved => x.notResolved,
                Sort.overdue => x.overdueRate,
                Sort.fastest => -(x.avgDays ?? 9999),
                Sort.resolved => x.resolvedRate,
                Sort.improved => change(x),
              };
          String shown(DeptStat x) => switch (_sort) {
                Sort.complaints => '${x.total}',
                Sort.notResolved => '${x.notResolved}',
                Sort.overdue => percent(x.overdueRate),
                Sort.fastest => '${x.avgDays?.toStringAsFixed(0) ?? '-'} days',
                Sort.resolved => percent(x.resolvedRate),
                Sort.improved => '${change(x) >= 0 ? '+' : ''}${(change(x) * 100).round()} points',
              };
          final ranked = all.where((e) => enough(e.$2)).toList()..sort((a, b) => score(b.$2).compareTo(score(a.$2)));
          final few = all.where((e) => !enough(e.$2)).toList();
          int sum(int Function(DeptStat) f) => all.fold(0, (a, e) => a + f(e.$2));
          return PageBody(children: [
            const SizedBox(height: 132, child: Photo('lahore')),
            const SizedBox(height: 14),
            Text('Who responds, who does not', style: context.t.headlineMedium),
            const SizedBox(height: 6),
            Text('Based on posts by RexolveX users, not every complaint in Pakistan. More posts do not prove worse service.',
                style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
            if (red.isNotEmpty) ...[
              const SectionTitle('Most unsolved right now', note: 'Posts from the last 30 days that users say are not solved'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  for (final (i, x) in red.indexed) ...[
                    if (i > 0) const Divider(indent: 16),
                    ListTile(
                      onTap: () => push(context, DepartmentScreen(department: s.department(x.departmentId))),
                      leading: CompanyLogo(x.departmentId, size: 40),
                      title: Text(x.company, style: context.t.titleMedium),
                      subtitle: Text(
                          x.askedAt == null
                              ? x.sector
                              : x.answered
                                  ? 'Asked by RexolveX, answered'
                                  : 'Asked by RexolveX on ${niceDate(x.askedAt!)}, no answer yet',
                          style: context.t.bodySmall),
                      trailing: Tag('${x.open} not solved', Tone.bad),
                    ),
                  ],
                ]),
              ),
              const SectionTitle('Full report card'),
            ] else
              const SizedBox(height: 14),
            Filters(children: [
              periodFilter(context, _days, (v) => setState(() => _days = v)),
              _provinceFilter(context, s, _province, (v) => setState(() {
                    _province = v;
                    _city = null;
                  })),
              cityFilter(context, s, _city, (v) => setState(() => _city = v), province: _province),
              categoryFilter(context, s, _category, (v) => setState(() => _category = v)),
              FilterButton(
                  label: 'Sector',
                  value: _sector,
                  onTap: () async {
                    final r = await pickOne(context, 'Sector', [for (final x in {for (final d in s.departments) d.sector}) Option(x, x)]);
                    if (r != null) setState(() => _sector = r.value);
                  },
                  onClear: () => setState(() => _sector = null)),
            ]),
            const SizedBox(height: 12),
            if (all.isEmpty)
              const EmptyState(icon: AppIcons.bar_chart_outlined, title: 'No posts yet', body: 'Numbers appear here after the first posts for this filter.')
            else ...[
              NumberGrid([
                NumberTile('${sum((x) => x.total)}', 'Posts'),
                NumberTile('${sum((x) => x.replied)}', 'Got a reply'),
                NumberTile('${sum((x) => x.overdue)}', 'Overdue', tone: Tone.bad),
                NumberTile('${sum((x) => x.closed)}', 'They say closed'),
                NumberTile('${sum((x) => x.resolved)}', 'Citizens say resolved', tone: Tone.good),
                NumberTile('${sum((x) => x.notResolved)}', 'Citizens say not resolved', tone: Tone.bad),
              ]),
              SelectField(
                label: 'Rank by',
                value: _sort.label,
                icon: AppIcons.sort,
                onTap: () async {
                  final r = await pickOne(context, 'Rank by', [for (final x in Sort.values) Option(x, x.label)]);
                  if (r != null) setState(() => _sort = r.value);
                },
              ),
              for (final (i, e) in ranked.indexed) _RankRow(place: i + 1, department: e.$1, stat: e.$2, value: shown(e.$2)),
              if (few.isNotEmpty) ...[
                SectionTitle('Not enough data yet', note: 'Rates are shown from ${Config.minimumSample} posts or answers, to be fair to everyone.'),
                for (final e in few) _RankRow(department: e.$1, stat: e.$2, value: plural(e.$2.total, 'post')),
              ],
              const SectionTitle('Last 6 months', note: 'All companies, by filing date'),
              Panel(child: TrendChart(trend)),
            ],
            const SampleCheck(),
          ]);
        },
      ),
    );
  }
}

class Filters extends StatelessWidget {
  final List<Widget> children;
  const Filters({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: children);
}

Widget periodFilter(BuildContext context, int? value, ValueChanged<int?> set) => FilterButton(
    label: 'All time',
    value: value == null ? null : periods[value],
    onTap: () async {
      final r = await pickOne(context, 'Period', [for (final e in periods.entries) Option(e.key, e.value)]);
      if (r != null) set(r.value);
    },
    onClear: () => set(null));
Widget _provinceFilter(BuildContext context, AppSession s, String? value, ValueChanged<String?> set) => FilterButton(
    label: 'Province',
    value: value,
    onTap: () async {
      final r = await pickOne(context, 'Province', [for (final p in {for (final c in s.cities) c.province}) Option(p, p)]);
      if (r != null) set(r.value);
    },
    onClear: () => set(null));
Widget cityFilter(BuildContext context, AppSession s, int? value, ValueChanged<int?> set, {String? province}) => FilterButton(
    label: 'City',
    value: value == null ? null : s.city(value).name,
    onTap: () async {
      final r = await pickOne(context, 'City', [for (final c in s.cities) if (province == null || c.province == province) Option(c.id, c.name, c.province)]);
      if (r != null) set(r.value);
    },
    onClear: () => set(null));
Widget categoryFilter(BuildContext context, AppSession s, int? value, ValueChanged<int?> set) => FilterButton(
    label: 'Category',
    value: value == null ? null : s.category(value).name,
    onTap: () async {
      final r = await pickOne(context, 'Category', [for (final c in s.categories) Option(c.id, c.name)]);
      if (r != null) set(r.value);
    },
    onClear: () => set(null));

class _RankRow extends StatelessWidget {
  final int? place;
  final Department department;
  final DeptStat stat;
  final String value;
  const _RankRow({this.place, required this.department, required this.stat, required this.value});
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => push(context, DepartmentScreen(department: department)),
        child: Row(children: [
          if (place != null) SizedBox(width: 26, child: Text('$place', style: context.t.titleMedium?.copyWith(color: context.c.muted))),
          CompanyLogo(department.id, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(department.shortName, style: context.t.titleMedium),
              Text('${stat.replied} of ${stat.total} got a reply', style: context.t.bodySmall),
            ]),
          ),
          const SizedBox(width: 8),
          Text(value, style: context.t.titleMedium),
          const SizedBox(width: 6),
          Icon(AppIcons.chevron_right, color: context.c.muted),
        ]),
      );
}

class DepartmentScreen extends StatelessWidget {
  final Department department;
  const DepartmentScreen({super.key, required this.department});
  @override
  Widget build(BuildContext context) {
    final d = department;
    return Scaffold(
      appBar: AppBar(title: Text(d.shortName)),
      body: Loader<(DeptStat, List<MonthPoint>, Map<String, int>, Map<String, int>, List<CompanyNotice>)>(
        load: () async => ((await Api.stats())[d.id] ?? DeptStat.empty(d.id), await Api.trend(d.id), await Api.breakdown('category', d.id), await Api.breakdown('city', d.id), await Api.companyNotices(d.id)),
        builder: (context, data) {
          final (x, trend, categories, cities, notices) = data;
          String rate(double v, int sample) => sample >= Config.minimumSample ? percent(v) : '-';
          return PageBody(children: [
            Row(children: [
              CompanyLogo(d.id, size: 64),
              const SizedBox(width: 14),
              Expanded(child: Text(d.name, style: context.t.headlineMedium?.copyWith(fontSize: 23))),
            ]),
            const SizedBox(height: 6),
            Text(d.description, style: context.t.bodyLarge?.copyWith(color: context.c.muted)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (d.website != null) ActionChip(avatar: const Icon(AppIcons.open_in_new, size: 18), label: const Text('Official website'), onPressed: () => openLink(context, d.website!)),
              if (d.helpline != null) ActionChip(avatar: const Icon(AppIcons.call_outlined, size: 18), label: Text('Call ${d.helpline}'), onPressed: () => openLink(context, 'tel:${d.helpline}')),
            ]),
            const SizedBox(height: 14),
            if (d.responseDays != null)
              Notice('Published reply time: ${d.responseDays} days.', action: 'See the official source', onAction: () => openLink(context, d.responseSource!))
            else
              const Notice('No official reply time is published, so nothing is marked overdue.'),
            if (notices.isNotEmpty) ...[
              const SectionTitle('Asked by RexolveX', note: 'Our team asks companies why posts are not solved'),
              for (final n in notices.take(3)) NoticeCard(n),
            ],
            if (x.total == 0)
              const EmptyState(icon: AppIcons.inbox_outlined, title: 'No posts yet', body: 'There is nothing to show for this company yet.')
            else ...[
              const SectionTitle('Numbers', note: 'All time'),
              NumberGrid([
                NumberTile('${x.total}', 'Posts'),
                NumberTile('${x.awaiting + x.underProcess}', 'Waiting for a reply'),
                NumberTile('${x.overdue}', 'Overdue', tone: x.overdue > 0 ? Tone.bad : Tone.plain),
                NumberTile(rate(x.replyRate, x.total), 'Reply rate'),
                NumberTile(x.avgDays == null ? '-' : x.avgDays!.toStringAsFixed(0), 'Average days to reply'),
                NumberTile(rate(x.resolvedRate, x.confirmed), 'Citizens say resolved', tone: Tone.good),
              ]),
              if (x.total < Config.minimumSample) Text('Rates appear from ${Config.minimumSample} posts.', style: context.t.bodySmall),
              const SectionTitle('Closed or really solved?', note: 'What the company says and what citizens say'),
              Panel(
                child: BarList({
                  'Company says closed': x.closed,
                  'Citizens say resolved': x.resolved,
                  'Citizens say partly resolved': x.partial,
                  'Citizens say not resolved': x.notResolved,
                  'Citizens have not answered': x.unconfirmed,
                }),
              ),
              Text('${x.official} of ${x.total} statuses come from the official account. The rest were reported by citizens. ${plural(x.reopened, 'complaint')} reopened.', style: context.t.bodySmall),
              const SectionTitle('Last 6 months'),
              Panel(child: TrendChart(trend)),
              const SectionTitle('Most reported problems'),
              Panel(child: BarList(categories)),
              const SectionTitle('Where complaints come from'),
              Panel(child: BarList(cities)),
              const SizedBox(height: 6),
              OutlinedButton(onPressed: () => push(context, FeedScreen(department: d.id)), child: const Text('See all posts')),
            ],
          ]);
        },
      ),
    );
  }
}

class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key});
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  int? _a, _b, _days;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    Widget choose(String label, int? value, ValueChanged<int> set) => SelectField(
          label: label,
          value: value == null ? null : s.department(value).name,
          onTap: () async {
            final r = await pickOne(context, label, [for (final d in s.departments) Option(d.id, d.name, d.shortName)]);
            if (r != null) set(r.value);
          },
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Compare')),
      body: Loader<Map<int, DeptStat>>(
        key: ValueKey(_days),
        load: () => Api.stats(from: _days == null ? null : daysAgo(_days!)),
        builder: (context, stats) => PageBody(children: [
          choose('First company', _a, (v) => setState(() => _a = v)),
          choose('Second company', _b, (v) => setState(() => _b = v)),
          Filters(children: [periodFilter(context, _days, (v) => setState(() => _days = v))]),
          const SizedBox(height: 14),
          if (_a != null && _b != null)
            _table(context, s, stats[_a] ?? DeptStat.empty(_a!), stats[_b] ?? DeptStat.empty(_b!))
          else
            const EmptyState(icon: AppIcons.compare_arrows, title: 'Choose two', body: 'Compare companies that do the same work, for example LESCO and IESCO.'),
        ]),
      ),
    );
  }

  Widget _table(BuildContext context, AppSession s, DeptStat a, DeptStat b) {
    String rate(double v, int n) => n >= Config.minimumSample ? percent(v) : 'Not enough data';
    final rows = <(String, String, String)>[
      ('Posts', '${a.total}', '${b.total}'),
      ('Got a reply', rate(a.replyRate, a.total), rate(b.replyRate, b.total)),
      ('Average days to reply', a.avgDays?.toStringAsFixed(1) ?? '-', b.avgDays?.toStringAsFixed(1) ?? '-'),
      ('Overdue', rate(a.overdueRate, a.total), rate(b.overdueRate, b.total)),
      ('Citizens say resolved', rate(a.resolvedRate, a.confirmed), rate(b.resolvedRate, b.confirmed)),
      ('Reopened', '${a.reopened}', '${b.reopened}'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Panel(
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1.3), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(horizontalInside: BorderSide(color: context.c.line)),
          children: [
            TableRow(children: [
              const SizedBox(height: 44),
              Text(s.department(a.departmentId).shortName, style: context.t.titleMedium),
              Text(s.department(b.departmentId).shortName, style: context.t.titleMedium),
            ]),
            for (final r in rows)
              TableRow(children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 13), child: Text(r.$1, style: context.t.bodySmall)),
                Text(r.$2, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(r.$3, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ]),
          ],
        ),
      ),
      Text('They serve areas of different size, so compare rates before totals.', style: context.t.bodySmall),
    ]);
  }
}

class IssueMapScreen extends StatefulWidget {
  const IssueMapScreen({super.key});
  @override
  State<IssueMapScreen> createState() => _IssueMapScreenState();
}

class _IssueMapScreenState extends State<IssueMapScreen> {
  int? _category, _department, _days;
  bool _unresolvedOnly = false;

  void _open(Hotspot h) => showSheet<void>(context,
      title: '${h.area}, ${h.city}',
      builder: (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${plural(h.total, 'post')}, mostly about ${h.category.toLowerCase()}.', style: d.t.bodyLarge),
            const SizedBox(height: 4),
            Text('${h.unresolved} not confirmed as resolved.', style: d.t.bodyLarge),
            const SizedBox(height: 10),
            Text('Places are rounded to about 1 km to protect homes.', style: d.t.bodySmall),
          ]));

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    return Scaffold(
      appBar: AppBar(title: const Text('Issue map')),
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Filters(children: [
            categoryFilter(context, s, _category, (v) => setState(() => _category = v)),
            FilterButton(
                label: 'Company',
                value: _department == null ? null : s.department(_department!).shortName,
                onTap: () async {
                  final r = await pickOne(context, 'Company', [for (final d in s.departments) Option(d.id, d.name, d.shortName)]);
                  if (r != null) setState(() => _department = r.value);
                },
                onClear: () => setState(() => _department = null)),
            periodFilter(context, _days, (v) => setState(() => _days = v)),
            FilterChip(label: const Text('Not resolved'), selected: _unresolvedOnly, onSelected: (v) => setState(() => _unresolvedOnly = v)),
          ]),
        ),
        Expanded(
          child: Loader<List<Hotspot>>(
            key: ValueKey((_category, _department, _days)),
            load: () => Api.hotspots(category: _category, department: _department, days: _days),
            builder: (context, all) {
              final spots = _unresolvedOnly ? all.where((h) => h.unresolved > 0).toList() : all;
              return Stack(children: [
                FlutterMap(
                  options: const MapOptions(initialCenter: LatLng(30.6, 70.6), initialZoom: 5.3, minZoom: 4, maxZoom: 15),
                  children: [
                    TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'pk.rexolvex.app'),
                    MarkerLayer(markers: [
                      for (final h in spots)
                        Marker(
                          point: LatLng(h.lat, h.lng),
                          width: 48,
                          height: 48,
                          child: GestureDetector(
                            onTap: () => _open(h),
                            child: Semantics(
                              button: true,
                              label: '${h.area}, ${plural(h.total, 'complaint')}',
                              child: Center(
                                child: Container(
                                  width: 28 + (h.total > 20 ? 20 : h.total).toDouble(),
                                  height: 28 + (h.total > 20 ? 20 : h.total).toDouble(),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: h.unresolved == 0 ? AppColors.flagGreen : const Color(0xFFA1281F),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2),
                                  ),
                                  child: Text('${_unresolvedOnly ? h.unresolved : h.total}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                    const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
                  ],
                ),
                Positioned(
                  left: 12,
                  top: 12,
                  right: 12,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: context.c.card, borderRadius: BorderRadius.circular(4), border: Border.all(color: context.c.line)),
                      child: Text(spots.isEmpty ? 'No posts for this filter yet' : 'Red: still open. Green: all resolved. Tap a circle.', style: context.t.bodySmall),
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class TrendingScreen extends StatefulWidget {
  const TrendingScreen({super.key});
  @override
  State<TrendingScreen> createState() => _TrendingScreenState();
}

class _TrendingScreenState extends State<TrendingScreen> {
  int? _city;
  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    return Scaffold(
      appBar: AppBar(title: const Text('Trending issues')),
      body: Loader<List<Trend>>(
        key: ValueKey(_city),
        load: () => Api.trending(_city),
        builder: (context, items) => PageBody(children: [
          Text('Posts added in the last 7 days, compared with the 7 days before.', style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
          const SizedBox(height: 10),
          Filters(children: [cityFilter(context, s, _city, (v) => setState(() => _city = v))]),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const EmptyState(icon: AppIcons.trending_flat, title: 'No new reports in two weeks', body: 'Trends appear when posts come in.')
          else ...[
            _AiSummary(items),
            for (final x in items)
              Panel(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(categoryIcon(x.icon), color: context.c.green),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(x.category, style: context.t.titleMedium),
                      Text('${x.city}. This week ${x.thisWeek}, last week ${x.lastWeek}', style: context.t.bodySmall),
                    ]),
                  ),
                  x.thisWeek > x.lastWeek
                      ? const Tag('Rising', Tone.bad)
                      : x.thisWeek < x.lastWeek
                          ? const Tag('Falling', Tone.good)
                          : const Tag('Same', Tone.plain),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}

/// Short AI summary of the numbers above. It gets counts only, no complaint text.
class _AiSummary extends StatefulWidget {
  final List<Trend> items;
  const _AiSummary(this.items);
  @override
  State<_AiSummary> createState() => _AiSummaryState();
}

class _AiSummaryState extends State<_AiSummary> {
  String? _text;
  @override
  Widget build(BuildContext context) {
    if (context.read<AppSession>().me == null) return const SizedBox.shrink();
    if (_text != null) return Notice(_text!, title: 'AI summary of the last 14 days', icon: AppIcons.auto_awesome_outlined);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BusyButton(
        label: 'Summarise with AI',
        icon: AppIcons.auto_awesome_outlined,
        outlined: true,
        onPressed: () async {
          String? text;
          final ok = await attempt(context, () async {
            final r = await Api.ai({
              'action': 'trends',
              'rows': [for (final x in widget.items) {'category': x.category, 'city': x.city, 'this_week': x.thisWeek, 'last_week': x.lastWeek}],
            });
            text = r['summary'] as String?;
          });
          if (ok && mounted) setState(() => _text = text);
        },
      ),
    );
  }
}
