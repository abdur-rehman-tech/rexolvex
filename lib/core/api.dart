import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'models.dart';

/// The only place that talks to Supabase. Screens call these methods.
class Api {
  static SupabaseClient get _db => Supabase.instance.client;
  static String get uid => _db.auth.currentUser!.id;
  static List<Map<String, dynamic>> _rows(dynamic data) => List<Map<String, dynamic>>.from(data as List);

  // ---- Lists ----
  static Future<List<City>> cities() async => _rows(await _db.from('cities').select().order('name', ascending: true)).map(City.fromJson).toList();
  static Future<List<Category>> categories() async =>
      _rows(await _db.from('categories').select().order('id', ascending: true)).map(Category.fromJson).toList();
  static Future<List<Portal>> portals() async => _rows(await _db.from('portals').select().order('id', ascending: true)).map(Portal.fromJson).toList();
  static Future<List<Department>> departments() async =>
      _rows(await _db.from('departments').select().order('short_name', ascending: true)).map(Department.fromJson).toList();

  /// Adds a row when [id] is null, otherwise edits it. Admin only (checked by the database).
  static Future<void> saveRow(String table, int? id, Map<String, dynamic> values) =>
      id == null ? _db.from(table).insert(values) : _db.from(table).update(values).eq('id', id);

  // ---- Profile ----
  static Future<Profile> myProfile() async => Profile.fromJson(await _db.from('profiles').select().eq('id', uid).single());
  static Future<void> saveProfile(String name, String username, int? city, bool status, bool reminders) => _db.rpc('update_my_profile',
      params: {'p_name': name, 'p_username': username.trim().toLowerCase(), 'p_city': city, 'p_notify_status': status, 'p_notify_reminders': reminders});

  /// True when the Google provider is turned on in the Supabase project.
  static Future<bool> googleOn() async {
    try {
      final r = await http.get(Uri.parse('${Config.supabaseUrl}/auth/v1/settings'), headers: {'apikey': Config.supabaseKey}).timeout(const Duration(seconds: 10));
      return r.statusCode == 200 && (jsonDecode(r.body)['external']?['google'] ?? false) == true;
    } catch (_) {
      return false;
    }
  }

  static String avatarUrl(String path) => _db.storage.from('avatars').getPublicUrl(path);

  static String logoUrl(String path) => _db.storage.from('logos').getPublicUrl(path);

  /// Makes a picture small and removes hidden data such as the GPS place.
  static Future<Uint8List> _small(XFile file, int width) async {
    try {
      final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: width);
      final image = (await codec.getNextFrame()).image;
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      image.dispose();
      codec.dispose();
      return bytes;
    } catch (_) {
      throw const AppError('This picture could not be opened. Use a JPG or PNG picture.');
    }
  }

  /// Admin only (checked by the database).
  static Future<void> saveLogo(XFile file, Department d) async {
    final path = '${d.id}/${DateTime.now().millisecondsSinceEpoch}.png';
    await _db.storage.from('logos').uploadBinary(path, await _small(file, 256), fileOptions: const FileOptions(contentType: 'image/png'));
    await saveRow('departments', d.id, {'logo': path});
    if (d.logo != null) await _drop('logos', d.logo!);
  }

  static Future<void> saveAvatar(XFile file, String? old) async {
    final bytes = await _small(file, 400);
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.png';
    await _db.storage.from('avatars').uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/png'));
    try {
      await _db.rpc('set_avatar', params: {'p_path': path});
    } catch (_) {
      await _db.storage.from('avatars').remove([path]);
      rethrow;
    }
    if (old != null) await _drop('avatars', old);
  }

  static Future<void> removeAvatar(String old) async {
    await _db.rpc('set_avatar', params: {'p_path': null});
    await _drop('avatars', old);
  }

  /// The profile is already updated, so a file that stays behind is not an error for the user.
  static Future<void> _drop(String bucket, String path) async {
    try {
      await _db.storage.from(bucket).remove([path]);
    } catch (_) {}
  }

  static Future<bool> usernameFree(String name) async => await _db.rpc('username_free', params: {'p_username': name}) as bool;

  static Future<void> deleteAccount() async {
    final files = _rows(await _db.from('complaint_proofs').select('path').like('path', '$uid/%'));
    if (files.isNotEmpty) await _db.storage.from('proofs').remove([for (final f in files) f['path'] as String]);
    final picture = (await myProfile()).avatar;
    if (picture != null) await _drop('avatars', picture);
    await _db.rpc('delete_my_account');
    await _db.auth.signOut(scope: SignOutScope.local);
  }

  // ---- Complaints ----
  static Future<List<Complaint>> myComplaints() async =>
      _rows(await _db.from('complaints').select().eq('user_id', uid).order('created_at', ascending: false)).map(Complaint.fromJson).toList();
  static Future<Complaint> complaint(String id) async => Complaint.fromJson(await _db.from('complaints').select().eq('id', id).single());
  static Future<String> addComplaint(Map<String, dynamic> values) async =>
      (await _db.from('complaints').insert({...values, 'user_id': uid}).select('id').single())['id'] as String;
  static Future<List<TimelineEvent>> events(String id) async =>
      _rows(await _db.from('complaint_events').select().eq('complaint_id', id).order('id', ascending: false)).map(TimelineEvent.fromJson).toList();
  static Future<List<Proof>> proofs(String id) async =>
      _rows(await _db.from('complaint_proofs').select().eq('complaint_id', id).order('created_at', ascending: true)).map(Proof.fromJson).toList();
  static final _links = <String, Future<String>>{};
  /// Private link that works for one hour. Kept so pictures do not reload while scrolling.
  static Future<String> publicPhoto(String path) => _links[path] ??= _db.storage.from('proofs').createSignedUrl(path, 3600);
  static Future<String> proofUrl(String path) => _db.storage.from('proofs').createSignedUrl(path, 900);

  static Future<void> uploadProof(String complaintId, XFile file, {String kind = 'proof'}) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > 20 * 1024 * 1024) throw const AppError('This file is larger than 20 MB. Choose a smaller one.');
    var ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
    const types = {
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'webp': 'image/webp',
      'heic': 'image/heic',
      'mp4': 'video/mp4',
      'mov': 'video/quicktime',
    };
    if (!types.containsKey(ext)) throw const AppError('Use a JPG, PNG, WEBP, HEIC, MP4 or MOV file.');
    final path = '$uid/$complaintId/${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(9999)}.$ext';
    await _db.storage.from('proofs').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: types[ext]));
    try {
      await _db
          .from('complaint_proofs')
          .insert({'complaint_id': complaintId, 'path': path, 'kind': kind, 'sha256': sha256.convert(bytes).toString()});
    } catch (_) {
      await _db.storage.from('proofs').remove([path]);
      rethrow;
    }
  }

  static Future<void> reportStatus(String id, String status, DateTime on, String note) =>
      _db.rpc('report_department_status', params: {'p_id': id, 'p_status': status, 'p_on': sqlDate(on), 'p_note': note});
  static Future<void> confirm(String id, String status, bool contacted, bool satisfied, String note) => _db.rpc('confirm_resolution',
      params: {'p_id': id, 'p_status': status, 'p_contacted': contacted, 'p_satisfied': satisfied, 'p_note': note});
  static Future<void> followUp(String id, String note, DateTime? remind) =>
      _db.rpc('add_followup', params: {'p_id': id, 'p_note': note, 'p_remind': remind == null ? null : sqlDate(remind)});
  static Future<void> escalate(String id, int portal, String ticket, DateTime filed) =>
      _db.rpc('add_escalation', params: {'p_id': id, 'p_portal': portal, 'p_ticket': ticket, 'p_filed': sqlDate(filed)});
  static Future<void> withdraw(String id) async {
    final files = await proofs(id);
    await _db.rpc('withdraw_complaint', params: {'p_id': id});
    if (files.isNotEmpty) await _db.storage.from('proofs').remove([for (final f in files) f.path]);
  }

  // ---- Notifications (live) ----
  static Stream<List<AppNotice>> notices() async* {
    final user = uid;
    while (_db.auth.currentUser?.id == user) {
      try {
        yield _rows(await _db.from('notifications').select().eq('user_id', user).order('id', ascending: false).limit(60)).map(AppNotice.fromJson).toList();
      } catch (e) {
        yield* Stream.error(e);
      }
      try {
        final live = _db.from('notifications').stream(primaryKey: ['id']).eq('user_id', user).order('id', ascending: false).limit(60);
        await for (final rows in live) {
          yield rows.map(AppNotice.fromJson).toList();
        }
      } catch (_) {
        // The live connection dropped. Load again after a short wait.
      }
      await Future<void>.delayed(const Duration(seconds: 20));
    }
  }

  static Future<void> markRead() => _db.rpc('mark_notifications_read');

  // ---- Public numbers ----
  static Future<Map<int, DeptStat>> stats({DateTime? from, DateTime? to, int? city, int? category, String? province}) async {
    final rows = _rows(await _db.rpc('department_stats', params: {
      'p_from': from == null ? null : sqlDate(from),
      'p_to': to == null ? null : sqlDate(to),
      'p_city': city,
      'p_category': category,
      'p_province': province,
    }));
    return {for (final r in rows) r['department_id'] as int: DeptStat.fromJson(r)};
  }

  static Future<List<MonthPoint>> trend([int? department]) async =>
      _rows(await _db.rpc('monthly_trend', params: {'p_department': department, 'p_months': 6})).map(MonthPoint.fromJson).toList();
  static Future<Map<String, int>> breakdown(String by, [int? department]) async => {
        for (final r in _rows(await _db.rpc('breakdown', params: {'p_by': by, 'p_department': department})))
          r['label'] as String: r['total'] as int
      };
  static Future<List<Trend>> trending(int? city) async =>
      _rows(await _db.rpc('trending', params: {'p_city': city})).map(Trend.fromJson).toList();
  static Future<List<Hotspot>> hotspots({int? category, int? department, int? days}) async =>
      _rows(await _db.rpc('hotspots', params: {'p_category': category, 'p_department': department, 'p_days': days}))
          .map(Hotspot.fromJson)
          .toList();
  // ---- Feed ----
  static Future<List<Post>> posts({String sort = 'new', String? search, String? username, int? city, int? category, int? department, String? id}) async =>
      _rows(await _db.rpc('posts', params: {
        'p_sort': sort,
        'p_search': search,
        'p_username': username,
        'p_city': city,
        'p_category': category,
        'p_department': department,
        'p_id': id,
      })).map(Post.fromJson).toList();
  static Future<List<PostComment>> comments(String id) async =>
      _rows(await _db.rpc('post_comments', params: {'p_id': id})).map(PostComment.fromJson).toList();
  static Future<void> addComment(String id, String body) => _db.from('comments').insert({'complaint_id': id, 'user_id': uid, 'body': body.trim()});
  static Future<void> deleteComment(String id) => _db.from('comments').delete().eq('id', int.parse(id));
  static Future<UserCard?> userCard(String username) async {
    final r = _rows(await _db.rpc('user_card', params: {'p_username': username}));
    return r.isEmpty ? null : UserCard.fromJson(r.first);
  }

  static Future<List<CompanyTrend>> topTrends() async => _rows(await _db.rpc('top_trends')).map(CompanyTrend.fromJson).toList();
  static Future<int> addCompany(String name, String sector) async => await _db.rpc('add_company', params: {'p_name': name, 'p_sector': sector}) as int;

  static Future<(int, int)> sameProblem(int city, int category, String area) async {
    final r = _rows(await _db.rpc('same_problem_count', params: {'p_city': city, 'p_category': category, 'p_area': area})).first;
    return (r['in_city'] as int, r['in_area'] as int);
  }

  static Future<void> like(String id, bool on) => on
      ? _db.from('supports').insert({'complaint_id': id, 'user_id': uid})
      : _db.from('supports').delete().eq('complaint_id', id).eq('user_id', uid);
  static Future<void> flag(String id, String reason) =>
      _db.from('flags').insert({'complaint_id': id, 'reporter_id': uid, 'reason': reason});

  // ---- Department account ----
  static Future<List<Map<String, dynamic>>> inbox() async => _rows(await _db.rpc('department_inbox'));
  static Future<void> reply(String id, String body, String status) =>
      _db.rpc('department_reply', params: {'p_id': id, 'p_body': body, 'p_status': status});

  // ---- Staff ----
  static Future<List<Profile>> users(String search) async {
    final q = search.replaceAll(RegExp(r'[,()%*\\"]'), ' ').trim();
    var query = _db.from('profiles').select();
    if (q.isNotEmpty) query = query.or('full_name.ilike.%$q%,username.ilike.%$q%,email.ilike.%$q%');
    return _rows(await query.order('created_at', ascending: false).limit(100)).map(Profile.fromJson).toList();
  }

  static Future<Profile> user(String id) async => Profile.fromJson(await _db.from('profiles').select().eq('id', id).single());
  static Future<void> setUser(String id, String role, int? department, bool suspended) =>
      _db.rpc('set_user', params: {'p_user': id, 'p_role': role, 'p_department': department, 'p_suspended': suspended});
  static Future<List<Map<String, dynamic>>> groups(String by) async => _rows(await _db.rpc('admin_groups', params: {'p_by': by}));
  static Future<List<Complaint>> complaintsOf({String? user, int? department}) async {
    var q = _db.from('complaints').select();
    q = user != null ? q.eq('user_id', user) : q.eq('department_id', department!);
    return _rows(await q.order('created_at', ascending: false).limit(200)).map(Complaint.fromJson).toList();
  }

  static Future<List<Map<String, dynamic>>> openFlags() async =>
      _rows(await _db.from('flags').select('*, complaints(code, title, description, review_status)').eq('status', 'open').order('created_at', ascending: true));
  /// keep, remove or block (removes the post and blocks its author)
  static Future<void> moderate(String id, String action, [String note = '']) => _db.rpc('moderate', params: {'p_id': id, 'p_action': action, 'p_note': note});

  // ---- Company notices ----
  static Future<List<CompanyNotice>> companyNotices([int? department]) async =>
      _rows(await _db.rpc('notices_of', params: {'p_department': department})).map(CompanyNotice.fromJson).toList();
  static Future<List<RedListRow>> redList() async => _rows(await _db.rpc('red_list')).map(RedListRow.fromJson).toList();
  static Future<void> sendNotice(int department, String message) => _db.rpc('send_notice', params: {'p_department': department, 'p_message': message});
  /// Company id, number of real unsolved posts, date of the oldest one.
  static Future<List<(int, int, DateTime)>> toAsk() async =>
      [for (final r in _rows(await _db.rpc('to_ask'))) (r['department_id'] as int, r['open'] as int, DateTime.parse(r['oldest']))];
  static Future<void> remindNotice(int id) => _db.rpc('remind_notice', params: {'p_id': id});
  static Future<void> answerNotice(int id, String reply) => _db.rpc('answer_notice', params: {'p_id': id, 'p_reply': reply});
  static Future<List<Map<String, dynamic>>> audit() async =>
      _rows(await _db.from('audit_log').select().order('id', ascending: false).limit(150));

  // ---- AI helper (Supabase Edge Function "rexolvex-ai") ----
  static Future<Map<String, dynamic>> ai(Map<String, dynamic> body) async {
    try {
      final res = await _db.functions.invoke('rexolvex-ai', body: body);
      return Map<String, dynamic>.from(res.data as Map);
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] is String) throw AppError(d['error'] as String);
      throw const AppError('The AI helper is not available right now. You can fill this in yourself.');
    }
  }

  static Future<Map<String, dynamic>> readProof(XFile file) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) throw const AppError('This picture is too large for AI reading. Fill the fields yourself.');
    return ai({'action': 'read', 'image': base64Encode(bytes), 'mime': file.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg'});
  }
}

/// An error with a message that is safe to show to the user.
class AppError implements Exception {
  final String message;
  const AppError(this.message);
}

String friendlyError(Object e) {
  if (e is AppError) return e.message;
  if (e is PostgrestException) return e.message;
  if (e is AuthException) return e.message;
  if (e is StorageException) return 'The file could not be uploaded. ${e.message}';
  final s = e.toString();
  if (s.contains('SocketException') || s.contains('ClientException') || s.contains('Failed host lookup')) {
    return 'No internet connection. Check it and try again.';
  }
  return 'Something went wrong. Please try again.';
}
