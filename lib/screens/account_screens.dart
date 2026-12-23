import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart';
import 'add_complaint_screen.dart';
import 'admin_screens.dart';
import 'complaint_screens.dart';
import 'feed_screens.dart';
import 'public_screens.dart';

class HowItWorks extends StatelessWidget {
  final bool urdu;
  const HowItWorks({super.key, this.urdu = false});
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
        child: StepList(urdu: urdu, urdu ? _ur : _en),
      );
  static const _en = [
    ('File it on the official channel', 'Citizen\'s Portal, NEPRA, PTA, your bank or a helpline.'),
    ('Post it on RexolveX', 'Add a picture and tell what happened. Everyone sees it at once.'),
    ('We ask the company', 'Our team asks why it is not solved. Everyone sees if the company answers.'),
    ('No reply? Escalate', 'Get a ready letter in English or Urdu for the next authority.'),
    ('Tell everyone if it was solved', 'Your post shows Solved or Not solved, and the report card counts it.'),
  ];
  static const _ur = [
    ('پہلے سرکاری ادارے میں شکایت کریں', 'سٹیزن پورٹل، نیپرا، پی ٹی اے، بینک یا ہیلپ لائن پر۔'),
    ('پھر شکایت ریزولو ایکس میں درج کریں', 'تصویر اور تفصیل شامل کریں۔ پوسٹ فوراً سب کو نظر آئے گی۔'),
    ('ہم کمپنی سے پوچھیں گے', 'ہماری ٹیم پوچھے گی کہ مسئلہ حل کیوں نہیں ہوا۔ جواب سب کو نظر آئے گا۔'),
    ('جواب نہیں ملا؟ آگے بڑھائیں', 'اگلے ادارے کے لیے انگریزی یا اردو میں تیار خط حاصل کریں۔'),
    ('بتائیں کہ مسئلہ حل ہوا یا نہیں', 'آپ کی پوسٹ پر حل ہوا یا نہیں، سب کو نظر آئے گا۔'),
  ];
}

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});
  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  bool _urdu = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('How RexolveX works')),
        body: PageBody(children: [
          const SizedBox(height: 170, child: Photo('karachi')),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('English')), ButtonSegment(value: true, label: Text('اردو'))],
            selected: {_urdu},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _urdu = v.first),
          ),
          const SizedBox(height: 14),
          HowItWorks(urdu: _urdu),
          const SectionTitle('What the labels mean'),
          for (final (tag, text) in const [
            (Tag('Public', Tone.good), 'Everyone can see your post.'),
            (Tag('Hidden, being checked', Tone.warn), 'Five people reported the post. Our team is checking it.'),
            (Tag('5 days overdue', Tone.bad), 'The published reply time has passed.'),
            (Tag('Closed', Tone.info), 'The department says it is finished. This is not the same as resolved.'),
            (Tag('Resolved', Tone.good), 'You, the citizen, confirmed that the problem is gone.'),
          ])
            Panel(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [tag, const SizedBox(height: 8), Text(text)]),
            ),
        ]),
      );
}

/// Official channels, opened in one tap.
class PortalsScreen extends StatefulWidget {
  const PortalsScreen({super.key});
  @override
  State<PortalsScreen> createState() => _PortalsScreenState();
}

class _PortalsScreenState extends State<PortalsScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    final portals = s.portals.where((p) => p.active && (p.url != null || p.isEscalation) && '${p.name} ${p.description}'.toLowerCase().contains(_q)).toList();
    final companies = s.departments.where((d) => d.active && '${d.name} ${d.shortName} ${d.sector}'.toLowerCase().contains(_q)).toList();
    final sectors = {for (final d in companies) d.sector}.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Where to complain')),
      body: PageBody(children: [
        const Notice('Go to the department first. If it does not reply or you are not satisfied, use the authority above it. Save every reference number.'),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Search company, portal or problem'),
          onChanged: (v) => setState(() => _q = v.toLowerCase().trim()),
        ),
        if (portals.isEmpty && companies.isEmpty) const EmptyState(icon: AppIcons.search_off, title: 'Nothing found', body: 'Try another word.'),
        if (portals.isNotEmpty) SectionTitle('Official portals', note: plural(portals.length, 'place')),
        for (final p in portals)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: context.t.titleMedium),
              const SizedBox(height: 4),
              Text(p.description, style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
              if (p.url != null || p.helpline != null) const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (p.url != null) ActionChip(avatar: const Icon(AppIcons.open_in_new, size: 18), label: const Text('Open'), onPressed: () => openLink(context, p.url!)),
                if (p.helpline != null) ActionChip(avatar: const Icon(AppIcons.call_outlined, size: 18), label: Text(p.helpline!), onPressed: () => openLink(context, 'tel:${p.helpline}')),
              ]),
            ]),
          ),
        if (companies.isNotEmpty) SectionTitle('Companies', note: '${companies.length} in ${plural(sectors.length, 'group')}. Each one shows who to ask next'),
        for (final sector in sectors)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Panel(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                key: ValueKey((sector, _q.isEmpty)),
                initiallyExpanded: _q.isNotEmpty,
                leading: CompanyIcon(sectorIcon(sector), size: 40),
                subtitle: Text('${companies.where((d) => d.sector == sector).length} listed', style: context.t.bodySmall),
                title: Text(sector, style: context.t.titleMedium),
                children: [
                  for (final d in companies.where((d) => d.sector == sector))
                    ListTile(
                      leading: CompanyLogo(d.id, size: 36),
                      title: Text(d.shortName),
                      subtitle: Text('Then ${s.nextAuthority(d).name}${d.responseDays == null ? '' : ', after ${d.responseDays} days'}', style: context.t.bodySmall),
                      trailing: d.website == null ? null : Icon(AppIcons.open_in_new, size: 18, color: context.c.green),
                      onTap: d.website == null ? null : () => openLink(context, d.website!),
                    ),
                ],
              ),
            ),
          ),
      ]),
    );
  }
}

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});
  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  late final _stream = Api.notices();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notifications'), actions: [TextButton(onPressed: () => attempt(context, Api.markRead), child: const Text('Mark all read')), const SizedBox(width: 8)]),
        body: StreamBuilder<List<AppNotice>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) return PageBody(children: [EmptyState(icon: AppIcons.cloud_off_outlined, title: 'Could not load notifications', body: friendlyError(snap.error!))]);
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            return PageBody(children: [
              if (list.isEmpty) const EmptyState(icon: AppIcons.notifications_none, title: 'Nothing new', body: 'Updates about your complaints will appear here.'),
              for (final n in list)
                Panel(
                  color: n.isRead ? null : context.c.greenSoft,
                  padding: const EdgeInsets.all(14),
                  onTap: n.complaintId == null ? null : () => push(context, (n.title == 'New comment' || n.title == 'Your post is live' || n.title.startsWith('We asked') || n.title.endsWith('answered')) ? PostScreen(id: n.complaintId!) : ComplaintScreen(id: n.complaintId!)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n.title, style: context.t.titleMedium),
                    const SizedBox(height: 2),
                    Text(n.body.startsWith('@') ? n.body.substring(1) : n.body),
                    const SizedBox(height: 4),
                    Text(timeAgo(n.at), style: context.t.bodySmall),
                  ]),
                ),
            ]);
          },
        ),
      );
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    final me = s.me;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget link(IconData icon, String title, VoidCallback onTap) => ListTile(
        leading: Icon(icon, color: context.c.green), title: Text(title, style: context.t.titleMedium), trailing: Icon(AppIcons.chevron_right, color: context.c.muted), onTap: onTap);
    Widget group(List<Widget> rows) => Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) const Divider(indent: 56), r]
        ]));
    return Scaffold(
      appBar: AppBar(title: const Text('More'), actions: [
        IconButton(
          tooltip: dark ? 'Light mode' : 'Dark mode',
          onPressed: () => s.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
          icon: Icon(dark ? AppIcons.sun : AppIcons.moon),
        ),
        const SizedBox(width: 6),
      ]),
      body: PageBody(children: [
        if (me == null)
          Notice('You can read all posts without an account. Sign in to post, comment and track your own complaints.', title: 'You are visiting as a guest', icon: AppIcons.person_outline, action: 'Sign in or create account', onAction: () => Navigator.pushNamed(context, Routes.signIn))
        else
          Panel(
            onTap: () => Navigator.pushNamed(context, Routes.profile),
            child: Row(children: [
              Avatar(me.username, size: 56, image: me.avatar),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(me.username, style: context.t.titleMedium),
                  Text(me.email, style: context.t.bodySmall, overflow: TextOverflow.ellipsis),
                  Text(me.avatar == null ? 'Add a profile picture' : 'Edit profile', style: context.t.bodyMedium?.copyWith(color: context.c.green, fontWeight: FontWeight.w700)),
                ]),
              ),
              Icon(AppIcons.edit_outlined, color: context.c.muted),
            ]),
          ),
        if (me?.isStaff ?? false) group([link(AppIcons.verified_user_outlined, 'Admin panel', () => push(context, const AdminScreen()))]),
        group([
          link(AppIcons.account_balance_outlined, 'Where to complain', () => Navigator.pushNamed(context, Routes.portals)),
          if (me != null) link(AppIcons.dynamic_feed_outlined, 'My public posts', () => push(context, FeedScreen(username: me.username))),
          link(AppIcons.bar_chart_outlined, 'Report card', () => push(context, const ReportCardScreen())),
          link(AppIcons.map_outlined, 'Issue map', () => Navigator.pushNamed(context, Routes.map)),
          link(AppIcons.trending_up, 'Trending issues', () => Navigator.pushNamed(context, Routes.trending)),
          link(AppIcons.compare_arrows, 'Compare companies', () => Navigator.pushNamed(context, Routes.compare)),
        ]),
        group([
          link(AppIcons.help_outline, 'How RexolveX works', () => Navigator.pushNamed(context, Routes.guide)),
          link(AppIcons.calculate_outlined, 'How we count', () => push(context, const HowWeCountScreen())),
          link(AppIcons.policy_outlined, 'Terms and privacy', () => push(context, const PolicyScreen())),
          link(AppIcons.info_outline, 'About and photo credits', () => push(context, const AboutRexolveXScreen())),
        ]),
        if (me != null) ...[
          const SizedBox(height: 24),
          OutlinedButton(onPressed: () => attempt(context, () => Supabase.instance.client.auth.signOut(scope: SignOutScope.local)), child: const Text('Sign out')),
        ],
      ]),
    );
  }
}

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});
  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _name = TextEditingController(), _username = TextEditingController();
  int? _city;
  bool _status = true, _reminders = true;

  @override
  void initState() {
    super.initState();
    final me = context.read<AppSession>().me;
    if (me == null) return;
    _name.text = me.name;
    _username.text = me.username;
    _city = me.cityId;
    _status = me.notifyStatus;
    _reminders = me.notifyReminders;
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _picture(Profile me) async {
    final how = await pickOne(context, 'Profile picture', [
      const Option('gallery', 'Choose a picture'),
      const Option('camera', 'Take a photo'),
      if (me.avatar != null) const Option('remove', 'Remove picture'),
    ]);
    if (how == null || !mounted) return;
    final s = context.read<AppSession>();
    XFile? file;
    if (how.value != 'remove') {
      try {
        file = await ImagePicker().pickImage(source: how.value == 'camera' ? ImageSource.camera : ImageSource.gallery, maxWidth: 1200);
      } catch (_) {
        if (mounted) toast(context, 'The camera or gallery could not be opened. Check the permission in your phone settings.');
      }
      if (file == null) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final ok = await attempt(context, () => file == null ? Api.removeAvatar(me.avatar!) : Api.saveAvatar(file, me.avatar), done: file == null ? 'Picture removed.' : 'Picture saved.');
    if (ok) await s.load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    final me = s.me;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: PageBody(children: [
        if (me != null) ...[
          Center(
            child: Semantics(
              button: true,
              label: me.avatar == null ? 'Add a profile picture' : 'Change profile picture',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _busy ? null : () => _picture(me),
                child: Stack(children: [
                  Avatar(me.username, size: 112, image: me.avatar),
                  if (_busy) const Positioned.fill(child: Center(child: CircularProgressIndicator())),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: context.c.green, shape: BoxShape.circle, border: Border.all(color: context.c.bg, width: 3)),
                      child: Icon(AppIcons.photo_camera_outlined, size: 19, color: context.c.onGreen),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          TextButton(onPressed: _busy ? null : () => _picture(me), child: Text(me.avatar == null ? 'Add a picture' : 'Change picture')),
          Text('Everyone can see this picture. You can leave it empty.', textAlign: TextAlign.center, style: context.t.bodySmall),
          const SizedBox(height: 20),
        ],
        Field('Username', _username, helper: 'Everyone sees this on your posts and comments.'),
        Field('Full name', _name, helper: 'Used only in your letters. Never public.'),
        SelectField(
          label: 'City',
          value: _city == null ? null : s.city(_city!).name,
          onTap: () async {
            final r = await pickOne(context, 'City', [for (final c in s.cities) Option(c.id, c.name, c.province)]);
            if (r != null) setState(() => _city = r.value);
          },
        ),
        const SectionTitle('Notifications'),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Updates on my complaints'), value: _status, onChanged: (v) => setState(() => _status = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Deadlines and reminders'), value: _reminders, onChanged: (v) => setState(() => _reminders = v)),
        const SizedBox(height: 16),
        BusyButton(
          label: 'Save changes',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => Api.saveProfile(_name.text, _username.text, _city, _status, _reminders), done: 'Profile saved.')) {
              await s.load();
              nav.pop();
            }
          },
        ),
        const SizedBox(height: 32),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.c.red),
          onPressed: () async {
            final nav = Navigator.of(context);
            final sure = await confirmDialog(context, 'Delete your account?', 'Your profile, complaints and files will be removed for good. Public numbers will change too.', 'Delete account', danger: true);
            if (sure && context.mounted && await attempt(context, Api.deleteAccount, done: 'Your account is deleted.')) nav.popUntil((r) => r.isFirst);
          },
          child: const Text('Delete my account'),
        ),
      ]),
    );
  }
}

class _TextPage extends StatelessWidget {
  final String title;
  final List<(String, String)> sections;
  final List<Widget> extra;
  const _TextPage(this.title, this.sections, {this.extra = const []});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
          for (final x in sections) ...[
            const SizedBox(height: 14),
            Text(x.$1, style: context.t.titleMedium),
            const SizedBox(height: 4),
            Text(x.$2, style: context.t.bodyLarge),
          ],
          ...extra,
        ]),
      );
}

class HowWeCountScreen extends StatelessWidget {
  const HowWeCountScreen({super.key});
  @override
  Widget build(BuildContext context) => const _TextPage('How we count', [
        ('Which posts count', 'Every public post counts. Each one has a picture added by the user. RexolveX does not check every post before it appears, so these are statements by users, not proven facts.'),
        ('Reply rate', 'Posts where the company replied or closed the complaint, divided by all posts about it.'),
        ('Overdue', 'The published reply time has passed and there is no reply. Every deadline links to its official source. If none is published, we never call a complaint overdue.'),
        ('Resolved rate', 'Citizens who said "solved", divided by citizens who answered. A complaint closed by a department is not resolved until the citizen confirms it.'),
        ('Average days', 'Days from the filing date to the first reply, only for complaints that got one.'),
        ('Fair comparison', 'Rates and rankings by rate need at least ${Config.minimumSample} posts or answers. Population and service area differ, so a high total alone does not prove poor service.'),
        ('What this does not show', 'RexolveX knows only what citizens add here. People with a bad experience may be more likely to add a complaint. These are not official government statistics.'),
        ('Right of reply', 'Companies can answer every post and every question from RexolveX. Their answers are public. They cannot edit, hide or delete posts.'),
      ]);
}

class PolicyScreen extends StatelessWidget {
  const PolicyScreen({super.key});
  @override
  Widget build(BuildContext context) => const _TextPage('Terms and privacy', [
        ('Not an official channel', 'RexolveX does not replace government portals and does not send your complaint to any department.'),
        ('What is public', 'Your username, title, description, company, category, city, area, filing date, status and comments. The first picture is public unless you turn that off for a post.'),
        ('What stays private', 'Your real name, email, reference number and proof pictures. The RexolveX team can see them. An official company account sees the reference number, but not your name, email or private pictures.'),
        ('Your location', 'If you mark the map, the point is rounded to about 1 km before it is saved.'),
        ('AI helper', 'It is optional. If you use it, your text or picture is sent to Google Gemini. Nothing is saved until you check it.'),
        ('Be truthful', 'You confirm that each complaint and picture is true. If it is false, we remove it, block your account, and action can be taken against you.'),
        ('Reported posts', 'Five reports hide a post until our team checks it. The user is told the result.'),
        ('Be respectful', 'Do not name individual people and do not use abusive words. Such complaints are removed.'),
        ('Facts, not accusations', 'RexolveX shows numbers. It does not call any department corrupt or negligent.'),
        ('Your data, your choice', 'You can delete your account at any time. Your complaints and files are deleted with it.'),
      ]);
}

class AboutRexolveXScreen extends StatelessWidget {
  const AboutRexolveXScreen({super.key});
  static const _photos = [
    ('Faisal Mosque, Islamabad', 'Abdul Haseeb Mustafa, CC BY-SA', 'https://commons.wikimedia.org/wiki/File:Jamia_Masjid-e-Shah_Faisal.jpg'),
    ('Badshahi Mosque, Lahore', 'Muddiii, CC BY-SA', 'https://commons.wikimedia.org/wiki/File:Badshahi_Mosque_Sunset.jpg'),
    ('Sunday market, Karachi', 'Steve Evans, CC BY 2.0', 'https://commons.wikimedia.org/wiki/File:Karachi_-_Pakistan-market.jpg'),
  ];
  @override
  Widget build(BuildContext context) => _TextPage('About', const [
        ('RexolveX', 'Every voice. Every resolution. An independent student project that helps citizens of Pakistan track complaints and confirm what was really solved. It is not connected to the government.'),
      ], extra: [
        const SectionTitle('Photo credits', note: 'From Wikimedia Commons, resized and cropped'),
        for (final p in _photos)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(p.$1, style: context.t.titleMedium),
            subtitle: Text(p.$2, style: context.t.bodySmall),
            trailing: Icon(AppIcons.open_in_new, size: 18, color: context.c.green),
            onTap: () => openLink(context, p.$3),
          ),
        const SizedBox(height: 8),
        Text('Map data: OpenStreetMap contributors.', style: context.t.bodySmall),
        const SizedBox(height: 8),
        Text('Company names and logos belong to their owners. They are shown only to say which company a post is about. No company supports or runs RexolveX.', style: context.t.bodySmall),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: () => showLicensePage(context: context, applicationName: 'RexolveX'), child: const Text('Open source licences')),
      ]);
}
