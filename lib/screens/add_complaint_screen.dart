import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/icons.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart';
import 'complaint_screens.dart';

/// Lets the user take a photo or choose files.
Future<List<XFile>> chooseFiles(BuildContext context) async {
  final how = await pickOne(context, 'Add proof', const [
    Option('gallery', 'Choose screenshots or photos'),
    Option('camera', 'Take a photo'),
    Option('video', 'Choose a video', 'Up to 20 MB'),
  ]);
  if (how == null) return [];
  final picker = ImagePicker();
  switch (how.value) {
    case 'gallery':
      return picker.pickMultiImage(imageQuality: 85, maxWidth: 2000);
    case 'camera':
      final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2000);
      return [if (f != null) f];
    default:
      final f = await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 1));
      return [if (f != null) f];
  }
}

/// Four short steps: proof, where, details, check.
class AddComplaintScreen extends StatefulWidget {
  const AddComplaintScreen({super.key});
  @override
  State<AddComplaintScreen> createState() => _AddComplaintScreenState();
}

class _AddComplaintScreenState extends State<AddComplaintScreen> {
  static const _titles = ['Add a picture', 'Who is it about?', 'What happened?', 'Check and post'];
  int _step = 0;
  final _files = <XFile>[];
  int? _portal, _department, _category, _city;
  DateTime? _filed;
  LatLng? _point;
  bool _truth = false, _private = false, _showPhoto = true;
  final _ticket = TextEditingController(), _url = TextEditingController(), _area = TextEditingController();
  final _title = TextEditingController(), _story = TextEditingController();

  @override
  void initState() {
    super.initState();
    _city = context.read<AppSession>().me?.cityId;
  }

  @override
  void dispose() {
    for (final c in [_ticket, _url, _area, _title, _story]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _isVideo(XFile f) => RegExp(r'\.(mp4|mov)$', caseSensitive: false).hasMatch(f.name);

  String? _problem(AppSession s) {
    switch (_step) {
      case 0:
        return _files.any((f) => !_isVideo(f)) ? null : 'A picture is required. Add a screenshot, bill, receipt or photo.';
      case 1:
        if (_portal == null) return 'Choose where you filed the complaint.';
        if (_department == null) return 'Choose the department.';
        if (s.portal(_portal!).needsTicket && _ticket.text.trim().isEmpty) return 'Enter the reference number.';
        if (_filed == null) return 'Choose the date you filed it.';
        if (_url.text.trim().isNotEmpty && !_url.text.trim().startsWith('http')) return 'The tracking link should start with http.';
        return null;
      case 2:
        if (_category == null) return 'Choose a category.';
        if (_city == null) return 'Choose the city.';
        if (_area.text.trim().length < 2) return 'Write the area or sector.';
        if (_title.text.trim().length < 5) return 'Write a short title.';
        if (_story.text.trim().length < 15) return 'Describe the problem in a sentence or two.';
        return null;
      default:
        return _truth && _private ? null : 'Please read and tick both boxes first.';
    }
  }

  /// Chooses the matching category too, so there is one thing less to fill in.
  void _pickCompany(AppSession s, int id) {
    const match = {
      'Electricity': 'Electricity',
      'Gas': 'Gas',
      'Telecom': 'Telecom and internet',
      'Banking': 'Banking',
      'Police': 'Police',
      'Health': 'Health',
      'Education': 'Education',
      'Documents': 'Documents and ID',
      'Transport and post': 'Transport',
      'University': 'University',
      'Online shopping': 'Online shopping',
      'Food and rides': 'Food and rides',
      'Courier': 'Courier',
      'Water and sanitation': 'Water supply',
      'Roads and highways': 'Roads',
      'Traffic and transport': 'Traffic police and challan',
      'Intercity buses': 'Intercity buses',
      'Airlines and airports': 'Airlines and airports',
      'Land and property': 'Land and property',
      'Housing societies': 'Housing societies',
      'Welfare and pensions': 'Pension and welfare',
      'Tax': 'Tax',
      'Food and medicine safety': 'Food quality',
      'Mobile wallets': 'Mobile wallets',
      'Insurance': 'Insurance',
      'TV and media': 'TV and cable',
      'Fuel': 'Petrol pumps',
      'Supermarkets': 'Supermarkets',
      'Clothing and shoes': 'Clothing and shoes',
      'Electronics and appliances': 'Electronics and warranty',
      'Cars and bikes': 'Cars and bikes',
      'Travel and Hajj': 'Travel agents and Hajj',
    };
    final name = match[s.department(id).sector];
    setState(() {
      _department = id;
      for (final c in s.categories) {
        if (c.active && c.name == name) _category = c.id;
      }
    });
  }

  void _next(AppSession s) {
    final p = _problem(s);
    if (p != null) return toast(context, p);
    FocusScope.of(context).unfocus();
    setState(() => _step++);
  }

  Future<void> _save(AppSession s) async {
    final p = _problem(s);
    if (p != null) return toast(context, p);
    final sure = await confirmDialog(context, 'Is this complaint true?', 'If it is false, action can be taken against you and your account will be blocked from RexolveX.', 'Yes, post it');
    if (!sure || !mounted) return;
    final nav = Navigator.of(context);
    String? id;
    Object? uploadError;
    final ok = await attempt(context, () async {
      id = await Api.addComplaint({
        'title': _title.text.trim(),
        'description': _story.text.trim(),
        'portal_id': _portal,
        'department_id': _department,
        'category_id': _category,
        'city_id': _city,
        'area': _area.text.trim(),
        'lat': _point?.latitude,
        'lng': _point?.longitude,
        'ticket_no': _ticket.text.trim(),
        'tracking_url': _url.text.trim().isEmpty ? null : _url.text.trim(),
        'filed_at': sqlDate(_filed!),
        'show_photo': _showPhoto && _files.any((f) => !_isVideo(f)),
      });
      // Pictures first: the first picture makes the post public.
      final ordered = [..._files.where((f) => !_isVideo(f)), ..._files.where(_isVideo)];
      for (final f in ordered) {
        try {
          await Api.uploadProof(id!, f);
        } catch (e) {
          uploadError = e;
        }
      }
    });
    if (!ok || !mounted) return;
    final failed = uploadError;
    if (failed != null) toast(context, 'Saved, but a file was not added. ${friendlyError(failed)}');
    nav.pushReplacement(MaterialPageRoute(builder: (_) => SavedScreen(id: id!)));
  }

  /// AI reads the screenshot. Nothing is saved until the citizen checks it.
  Future<void> _readProof(AppSession s) async {
    Map<String, dynamic>? r;
    final ok = await attempt(context, () async => r = await Api.readProof(_files.first));
    if (!ok || r == null || !mounted) return;
    var found = 0;
    setState(() {
      final ticket = r!['ticket_no'], date = DateTime.tryParse('${r!['filed_at']}');
      if (ticket is String && ticket.isNotEmpty) {
        _ticket.text = ticket;
        found++;
      }
      if (date != null && !date.isAfter(DateTime.now()) && daysBetween(date, DateTime.now()) <= 730) {
        _filed = dayOnly(date);
        found++;
      }
      final d = _match(s.departments.where((d) => d.active), r!['department'], (d) => [d.name, d.shortName]);
      if (d != null) {
        _pickCompany(s, d.id);
        found++;
      }
      final p = _match(s.portals.where((p) => p.active), r!['portal'], (p) => [p.name]);
      if (p != null) {
        _portal = p.id;
        found++;
      }
    });
    if (found > 0) setState(() => _step = 1);
    toast(context, found == 0 ? 'The AI helper could not find details in this picture.' : 'AI filled ${plural(found, 'field')}. Please check them.');
  }

  T? _match<T>(Iterable<T> items, dynamic name, List<String> Function(T) names) {
    if (name is! String || name.trim().isEmpty) return null;
    final n = name.trim().toLowerCase();
    for (final x in items) {
      if (names(x).any((v) => v.toLowerCase() == n)) return x;
    }
    return null;
  }

  /// AI turns English, Urdu or Roman Urdu into a clear, formal description.
  Future<void> _improve(AppSession s) async {
    if (_story.text.trim().length < 10) return toast(context, 'First write a few words about the problem.');
    Map<String, dynamic>? r;
    final ok = await attempt(context, () async => r = await Api.ai({
          'action': 'write',
          'text': _story.text.trim(),
          'categories': [for (final c in s.categories.where((c) => c.active)) c.name],
        }));
    if (!ok || r == null || !mounted) return;
    final text = '${r!['description'] ?? ''}'.trim(), title = '${r!['title'] ?? ''}'.trim();
    final cat = _match(s.categories.where((c) => c.active), r!['category'], (c) => [c.name]);
    if (text.isEmpty) return toast(context, 'The AI helper returned nothing. Please try again.');
    final use = await showSheet<bool>(context,
        title: 'AI suggestion',
        builder: (d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: d.t.titleMedium),
              const SizedBox(height: 8),
              Text(text),
              if (cat != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Category: ${cat.name}', style: d.t.bodySmall)),
              const SizedBox(height: 14),
              Text('Check that every fact is still correct before you use it.', style: d.t.bodySmall),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Use this text')),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Keep my own words')),
            ]));
    if (use == true && mounted) {
      setState(() {
        _story.text = text;
        if (title.isNotEmpty) _title.text = title.length > 120 ? title.substring(0, 120) : title;
        if (cat != null) _category = cat.id;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    if (s.me == null) return Scaffold(appBar: AppBar(), body: const EmptyState(icon: AppIcons.lock_outline, title: 'Please sign in', body: 'Sign in to add a complaint.'));
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_titles[_step])),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Semantics(
              label: 'Step ${_step + 1} of 4',
              child: Row(children: [
                for (var i = 0; i < 4; i++)
                  Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: i == 3 ? 0 : 5),
                      decoration: BoxDecoration(color: i <= _step ? context.c.green : context.c.line, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
              ]),
            ),
          ),
          Expanded(
            child: PageBody(key: ValueKey(_step), children: switch (_step) { 0 => _proofStep(s), 1 => _whereStep(s), 2 => _detailStep(s), _ => _checkStep(s) }),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 688),
                child: Row(children: [
                  if (_step > 0) ...[OutlinedButton(onPressed: () => setState(() => _step--), child: const Text('Back')), const SizedBox(width: 10)],
                  Expanded(
                    child: _step < 3
                        ? FilledButton(onPressed: () => _next(s), child: const Text('Continue'))
                        : BusyButton(label: 'Post complaint', onPressed: () => _save(s)),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _proofStep(AppSession s) => [
        Notice('RexolveX does not send your complaint to the company. Complain to them first, then post it here.',
            title: 'Not filed yet?', action: 'Find the right portal', onAction: () => Navigator.pushNamed(context, Routes.portals)),
        const SizedBox(height: 6),
        Text('Add a picture. It is required.', style: context.t.titleLarge),
        const SizedBox(height: 6),
        Text('A screenshot of your complaint, the bill, a receipt or a photo of the problem. Without a picture you cannot post.',
            style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
        const SizedBox(height: 16),
        for (final f in _files)
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            child: Row(children: [
              Icon(AppIcons.attachment, color: context.c.green),
              const SizedBox(width: 10),
              Expanded(child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: 'Remove', onPressed: () => setState(() => _files.remove(f)), icon: const Icon(AppIcons.close)),
            ]),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            try {
              final f = await chooseFiles(context);
              if (mounted) setState(() => _files.addAll(f.take(6 - _files.length)));
            } catch (_) {
              if (mounted) toast(context, 'RexolveX could not open your photos. Allow photo access in your phone settings.');
            }
          },
          icon: const Icon(AppIcons.add_photo_alternate_outlined),
          label: Text(_files.isEmpty ? 'Add picture' : 'Add more'),
        ),
        if (_files.any((f) => !_isVideo(f)))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show the first picture in my post'),
            subtitle: Text('Hide your CNIC, phone, address and account number first.', style: context.t.bodySmall),
            value: _showPhoto,
            onChanged: (v) => setState(() => _showPhoto = v),
          ),
        if (_files.isNotEmpty) ...[
          const SizedBox(height: 10),
          BusyButton(label: 'Read details with AI', icon: AppIcons.document_scanner_outlined, outlined: true, onPressed: () => _readProof(s)),
          const SizedBox(height: 6),
          Text('Optional. The first picture is sent to Google Gemini to find the reference number and date. Hide your CNIC first.', style: context.t.bodySmall),
        ],
      ];

  List<Widget> _whereStep(AppSession s) {
    final portal = _portal == null ? null : s.portal(_portal!);
    final dept = _department == null ? null : s.department(_department!);
    final ticket = _ticket.text.trim().toUpperCase();
    final odd = portal?.ticketPattern != null && ticket.isNotEmpty && !RegExp(portal!.ticketPattern!).hasMatch(ticket);
    return [
      SelectField(
        label: 'Where did you file it?',
        value: portal?.name,
        onTap: () async {
          final r = await pickOne(context, 'Where did you file it?', [for (final p in s.portals.where((p) => p.active)) Option(p.id, p.name, p.description)]);
          if (r != null) setState(() => _portal = r.value);
        },
      ),
      SelectField(
        label: 'Company, department or university',
        value: dept?.name,
        onTap: () async {
          final r = await pickOne(context, 'Company, department or university', [
            const Option(-1, 'Not in the list? Add it', 'New company, department or university'),
            for (final d in s.departments.where((d) => d.active)) Option(d.id, d.name, '${d.shortName}, ${d.sector}'),
          ]);
          if (r == null || !mounted) return;
          if (r.value == -1) {
            final id = await showSheet<int>(context, title: 'Add a company', builder: (_) => const _NewCompanyForm());
            if (id == null || !mounted) return;
            _pickCompany(s, id);
          } else {
            _pickCompany(s, r.value);
          }
        },
      ),
      Field(portal != null && !portal.needsTicket ? 'Reference number (if you have one)' : 'Reference number', _ticket,
          hint: portal?.ticketExample == null ? null : 'Example: ${portal!.ticketExample}', onChanged: (_) => setState(() {})),
      if (odd)
        Notice('${portal.name} numbers usually look like ${portal.ticketExample}. Check yours again. You can still continue.', tone: Tone.warn, icon: AppIcons.warning_amber_rounded),
      SelectField(
        label: 'Date you filed it',
        value: _filed == null ? null : niceDate(_filed!),
        icon: AppIcons.calendar_today_outlined,
        onTap: () async {
          final d = await pickDate(context, initial: _filed);
          if (d != null) setState(() => _filed = d);
        },
      ),
      Field('Tracking link (optional)', _url, type: TextInputType.url, hint: 'https://'),
      if (dept != null)
        Notice(dept.responseDays == null
            ? 'No official reply time is published for ${dept.shortName}, so RexolveX will show the days since you filed.'
            : '${dept.shortName} should reply within ${dept.responseDays} days. RexolveX will count them for you.'),
    ];
  }

  List<Widget> _detailStep(AppSession s) => [
        SelectField(
          label: 'Category',
          value: _category == null ? null : s.category(_category!).name,
          onTap: () async {
            final r = await pickOne(context, 'Category', [for (final c in s.categories.where((c) => c.active)) Option(c.id, c.name)]);
            if (r != null) setState(() => _category = r.value);
          },
        ),
        SelectField(
          label: 'City',
          value: _city == null ? null : s.city(_city!).name,
          onTap: () async {
            final r = await pickOne(context, 'City', [for (final c in s.cities) Option(c.id, c.name, c.province)]);
            if (r != null) {
              setState(() {
                _city = r.value;
                _point = null;
              });
            }
          },
        ),
        Field('Area or sector', _area, hint: 'Example: G-9 or Johar Town', helper: 'This is public. Do not write your house number.', maxLength: 80),
        if (_city != null)
          SelectField(
            label: 'Mark the area on the map (optional)',
            value: _point == null ? null : 'Area marked',
            icon: AppIcons.map_outlined,
            helper: 'Saved to about 1 km, never your exact address.',
            onTap: () async {
              final city = s.city(_city!);
              final p = await push<LatLng>(context, AreaPicker(start: _point ?? LatLng(city.lat, city.lng)));
              if (p != null) setState(() => _point = p);
            },
          ),
        Field('Description', _story, lines: 5, maxLength: 4000, hint: 'What happened and since when? English, Urdu or Roman Urdu.', helper: 'Everyone can read this. Do not name individual people.'),
        BusyButton(label: 'Improve with AI', icon: AppIcons.auto_fix_high_outlined, outlined: true, onPressed: () => _improve(s)),
        const SizedBox(height: 6),
        Text('Optional. Your text is sent to Google Gemini.', style: context.t.bodySmall),
        const SizedBox(height: 16),
        Field('Short title', _title, maxLength: 120, hint: 'Example: No electricity for 10 days'),
      ];

  List<Widget> _checkStep(AppSession s) {
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: context.t.bodySmall), Text(v, style: context.t.bodyLarge)]),
        );
    return [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row('Title', _title.text.trim()),
          row('About', s.department(_department!).name),
          row('Filed on', '${s.portal(_portal!).name}, ${niceDate(_filed!)}'),
          if (_ticket.text.trim().isNotEmpty) row('Reference number', _ticket.text.trim().toUpperCase()),
          row('Category', s.category(_category!).name),
          row('Place', '${_area.text.trim()}, ${s.city(_city!).name}'),
          row('Description', _story.text.trim()),
          row('Pictures', '${plural(_files.length, 'file')}, ${_showPhoto ? 'first picture is public' : 'private'}'),
        ]),
      ),
      Loader<(int, int)>(
        load: () => Api.sameProblem(_city!, _category!, _area.text),
        builder: (context, n) => n.$1 == 0
            ? const SizedBox.shrink()
            : Notice('${plural(n.$1, 'post')} in ${s.city(_city!).name} about the same thing${n.$2 > 0 ? ', ${n.$2} in your area' : ''}.',
                title: 'You are not alone', icon: AppIcons.groups_outlined, tone: Tone.good),
      ),
      Panel(
        color: context.c.redSoft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(AppIcons.gavel, color: context.c.red),
            const SizedBox(width: 10),
            Expanded(child: Text('Read this before you post', style: context.t.titleMedium?.copyWith(color: context.c.red))),
          ]),
          const SizedBox(height: 8),
          Text('If this complaint or its picture is false, action can be taken against you and your account will be blocked from RexolveX.', style: context.t.bodyLarge),
          const SizedBox(height: 6),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _truth,
            onChanged: (v) => setState(() => _truth = v ?? false),
            title: Text('I already complained through: ${s.portal(_portal!).name}. Everything here is true.'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _private,
            onChanged: (v) => setState(() => _private = v ?? false),
            title: const Text('My picture shows no CNIC, phone number, address or account number.'),
          ),
        ]),
      ),
    ];
  }
}

/// Adds a company that is not in the list. Others see it after a first approved post.
class _NewCompanyForm extends StatefulWidget {
  const _NewCompanyForm();
  @override
  State<_NewCompanyForm> createState() => _NewCompanyFormState();
}

class _NewCompanyFormState extends State<_NewCompanyForm> {
  final _name = TextEditingController();
  String? _sector;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Field('Full name', _name, maxLength: 60),
      SelectField(
        label: 'What kind?',
        value: _sector,
        onTap: () async {
          final r = await pickOne(context, 'What kind?', [for (final x in {for (final d in s.departments) d.sector, 'Other company'}) Option(x, x)]);
          if (r != null) setState(() => _sector = r.value);
        },
      ),
      BusyButton(
        label: 'Add and use',
        onPressed: () async {
          final nav = Navigator.of(context);
          int? id;
          final ok = await attempt(context, () async => id = await Api.addCompany(_name.text, _sector ?? ''));
          if (!ok) return;
          await s.load();
          nav.pop(id);
        },
      ),
    ]);
  }
}

/// Tap the map to mark an approximate area.
class AreaPicker extends StatefulWidget {
  final LatLng start;
  const AreaPicker({super.key, required this.start});
  @override
  State<AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<AreaPicker> {
  late LatLng _point = widget.start;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Tap your area')),
        body: Column(children: [
          Expanded(
            child: FlutterMap(
              options: MapOptions(initialCenter: widget.start, initialZoom: 12, onTap: (_, p) => setState(() => _point = p)),
              children: [
                TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'pk.rexolvex.app'),
                MarkerLayer(markers: [
                  Marker(point: _point, width: 48, height: 48, alignment: Alignment.topCenter, child: const Icon(AppIcons.location_on, size: 46, color: AppColors.flagGreen)),
                ]),
                const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context, _point), child: const Text('Use this area'))),
            ),
          ),
        ]),
      );
}

class SavedScreen extends StatelessWidget {
  final String id;
  const SavedScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Loader<Complaint>(
          load: () => Api.complaint(id),
          builder: (context, c) => PageBody(padding: const EdgeInsets.fromLTRB(24, 8, 24, 32), children: [
            Align(alignment: Alignment.centerLeft, child: Icon(AppIcons.check_circle, size: 52, color: context.c.green)),
            const SizedBox(height: 16),
            Text(c.review == 'approved' ? 'Your post is live' : 'One picture is missing', style: context.t.headlineMedium),
            const SizedBox(height: 8),
            Text('Your RexolveX number is ${c.code}.', style: context.t.bodyLarge),
            if (c.review != 'approved') const Notice('The picture was not uploaded, so nobody can see this post yet. Open it and add a picture.', tone: Tone.warn, icon: AppIcons.warning_amber_rounded),
            const SectionTitle('What happens next'),
            const StepList([
              ('Everyone can see it', 'People can like it and comment.'),
              ('We ask the company', 'Our team asks why it is not solved, and shows the answer to everyone.'),
              ('You tell the result', 'Your post says Not solved until you confirm it is solved.'),
            ]),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ComplaintScreen(id: id))), child: const Text('Open complaint')),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Back to home')),
          ]),
        ),
      );
}

/// Numbered steps with a line between them.
class StepList extends StatelessWidget {
  final List<(String, String)> steps;
  final bool urdu;
  const StepList(this.steps, {super.key, this.urdu = false});
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
        child: Column(children: [
          for (final (i, s) in steps.indexed)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Column(children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: context.c.green, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: context.t.titleMedium?.copyWith(fontSize: 14, color: context.c.onGreen)),
                  ),
                  if (i < steps.length - 1) Expanded(child: Container(width: 2, color: context.c.line)),
                ]),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: urdu ? 0 : 4, bottom: 18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.$1, style: urdu ? urduStyle(context, size: 18) : context.t.titleMedium),
                      Text(s.$2, style: urdu ? urduStyle(context, size: 14.5) : context.t.bodyMedium?.copyWith(color: context.c.muted)),
                    ]),
                  ),
                ),
              ]),
            ),
        ]),
      );
}
