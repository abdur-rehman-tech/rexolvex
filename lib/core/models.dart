/// Plain data classes. Each one is built from a Supabase row.

DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();
DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole days between two dates, safe across clock changes.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthName(DateTime d) => _months[d.month - 1];
String niceDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
String sqlDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

String timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${plural(diff.inDays, 'day')} ago';
  return niceDate(d);
}

class City {
  final int id;
  final String name, province;
  final double lat, lng;
  City.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        province = j['province'],
        lat = (j['lat'] as num).toDouble(),
        lng = (j['lng'] as num).toDouble();
}

class Category {
  final int id;
  final String name, icon;
  final bool active;
  Category.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        icon = j['icon'],
        active = j['active'];
}

class Portal {
  final int id;
  final String name, description;
  final String? url, helpline, ticketPattern, ticketExample;
  final bool needsTicket, isEscalation, active;
  Portal.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        description = j['description'],
        url = j['url'],
        helpline = j['helpline'],
        ticketPattern = j['ticket_pattern'],
        ticketExample = j['ticket_example'],
        needsTicket = j['kind'] == 'portal',
        isEscalation = j['is_escalation'],
        active = j['active'];
}

class Department {
  final int id;
  final String name, shortName, sector, description;
  final String? website, helpline, responseSource, contactEmail, logo;
  final int? escalateTo, responseDays;
  final bool active;
  Department.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        shortName = j['short_name'],
        sector = j['sector'],
        description = j['description'],
        website = j['website'],
        helpline = j['helpline'],
        responseSource = j['response_source'],
        contactEmail = j['contact_email'],
        logo = j['logo'],
        escalateTo = j['escalate_to'],
        responseDays = j['response_days'],
        active = j['active'];
}

class Profile {
  final String id, name, username, email, role;
  final String? avatar;
  final int? cityId, departmentId;
  final int trust;
  final bool suspended, notifyStatus, notifyReminders;
  Profile.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['full_name'],
        username = j['username'] ?? 'user',
        email = j['email'],
        avatar = j['avatar'],
        role = j['role'],
        cityId = j['city_id'],
        departmentId = j['department_id'],
        trust = j['trust_score'],
        suspended = j['suspended'],
        notifyStatus = j['notify_status'],
        notifyReminders = j['notify_reminders'];
  bool get isAdmin => role == 'admin' && !suspended;
  bool get isStaff => (role == 'admin' || role == 'moderator') && !suspended;
  bool get isDepartment => role == 'department' && !suspended;
}

class Complaint {
  final String id, code, userId, title, description, area;
  final int portalId, departmentId, categoryId, cityId, reopened;
  final String? ticketNo, trackingUrl, reviewNote;
  final DateTime filedAt, createdAt;
  final DateTime? respondedOn, remindOn;
  final int? responseDays;
  final String review, departmentStatus, departmentSource, citizenStatus;
  final bool showPhoto;
  Complaint.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        code = j['code'],
        userId = j['user_id'],
        title = j['title'],
        description = j['description'],
        area = j['area'],
        portalId = j['portal_id'],
        departmentId = j['department_id'],
        categoryId = j['category_id'],
        cityId = j['city_id'],
        reopened = j['reopened_count'],
        ticketNo = j['ticket_no'],
        trackingUrl = j['tracking_url'],
        reviewNote = j['review_note'],
        filedAt = DateTime.parse(j['filed_at']),
        createdAt = _date(j['created_at'])!,
        respondedOn = _date(j['responded_on']),
        remindOn = _date(j['remind_on']),
        responseDays = j['response_days'],
        review = j['review_status'],
        showPhoto = j['show_photo'] ?? false,
        departmentStatus = j['department_status'],
        departmentSource = j['department_status_source'],
        citizenStatus = j['citizen_status'];

  int get daysOpen => daysBetween(filedAt, respondedOn ?? DateTime.now());
  DateTime? get dueOn => responseDays == null ? null : filedAt.add(Duration(days: responseDays!));
  int? get daysLeft => dueOn == null ? null : daysBetween(DateTime.now(), dueOn!);
  bool get noReply => respondedOn == null;
  bool get isOverdue => noReply && review != 'rejected' && citizenStatus != 'resolved' && (daysLeft ?? 0) < 0;
  bool get needsConfirmation => review != 'rejected' && !noReply && citizenStatus == 'unconfirmed';
  bool get canEscalate => review != 'rejected' && citizenStatus != 'resolved';
}

class Proof {
  final String id, kind, path;
  Proof.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kind = j['kind'],
        path = j['path'];
  bool get isVideo => path.endsWith('.mp4') || path.endsWith('.mov');
}

class TimelineEvent {
  final String kind, message, actor;
  final DateTime at;
  TimelineEvent.fromJson(Map<String, dynamic> j)
      : kind = j['kind'],
        message = j['message'],
        actor = j['actor'],
        at = _date(j['created_at'])!;
}

class AppNotice {
  final int id;
  final String title, body;
  final String? complaintId;
  final bool isRead;
  final DateTime at;
  AppNotice.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        title = j['title'],
        body = j['body'],
        complaintId = j['complaint_id'],
        isRead = j['is_read'],
        at = _date(j['created_at'])!;
}

/// Public numbers of one department. Only verified complaints are counted.
class DeptStat {
  final int departmentId, total, awaiting, underProcess, responded, closed;
  final int resolved, partial, notResolved, unconfirmed, overdue, reopened, official;
  final double? avgDays;
  DeptStat.fromJson(Map<String, dynamic> j)
      : departmentId = j['department_id'],
        total = j['total'],
        awaiting = j['awaiting'],
        underProcess = j['under_process'],
        responded = j['responded'],
        closed = j['closed'],
        resolved = j['resolved'],
        partial = j['partial'],
        notResolved = j['not_resolved'],
        unconfirmed = j['unconfirmed'],
        overdue = j['overdue'],
        reopened = j['reopened'],
        official = j['official'],
        avgDays = (j['avg_days'] as num?)?.toDouble();
  const DeptStat.empty(this.departmentId)
      : total = 0,
        awaiting = 0,
        underProcess = 0,
        responded = 0,
        closed = 0,
        resolved = 0,
        partial = 0,
        notResolved = 0,
        unconfirmed = 0,
        overdue = 0,
        reopened = 0,
        official = 0,
        avgDays = null;

  int get replied => responded + closed;
  int get confirmed => resolved + partial + notResolved;
  double get replyRate => total == 0 ? 0 : replied / total;
  double get overdueRate => total == 0 ? 0 : overdue / total;

  /// Of the citizens who answered, how many said "resolved".
  double get resolvedRate => confirmed == 0 ? 0 : resolved / confirmed;
}

class MonthPoint {
  final DateTime month;
  final int total, responded, resolved;
  MonthPoint.fromJson(Map<String, dynamic> j)
      : month = DateTime.parse(j['month']),
        total = j['total'],
        responded = j['responded'],
        resolved = j['resolved'];
}

class Hotspot {
  final double lat, lng;
  final String city, area, category;
  final int total, unresolved;
  Hotspot.fromJson(Map<String, dynamic> j)
      : lat = (j['lat'] as num).toDouble(),
        lng = (j['lng'] as num).toDouble(),
        city = j['city'],
        area = j['area'],
        category = j['category'],
        total = j['total'],
        unresolved = j['unresolved'];
}

class Trend {
  final String category, icon, city;
  final int thisWeek, lastWeek;
  Trend.fromJson(Map<String, dynamic> j)
      : category = j['category'],
        icon = j['icon'],
        city = j['city'],
        thisWeek = j['this_week'],
        lastWeek = j['last_week'];
}

/// One public post. The real name of the citizen is never part of it.
class Post {
  final String id, code, username, title, body, category, icon, department, city, area, departmentStatus, citizenStatus;
  final String? photo, avatar;
  final int departmentId, likes, comments;
  final DateTime filedAt, createdAt;
  final DateTime? respondedOn, askedAt, answeredAt;
  final int? responseDays;
  final bool iLike, isMine;
  Post.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        code = j['code'],
        username = j['username'],
        title = j['title'],
        body = j['body'],
        photo = j['photo'],
        avatar = j['avatar'],
        category = j['category'],
        icon = j['icon'],
        departmentId = j['department_id'],
        department = j['department'],
        city = j['city'],
        area = j['area'],
        departmentStatus = j['department_status'],
        citizenStatus = j['citizen_status'],
        filedAt = DateTime.parse(j['filed_at']),
        createdAt = _date(j['created_at'])!,
        respondedOn = _date(j['responded_on']),
        responseDays = j['response_days'],
        likes = j['likes'],
        comments = j['comments'],
        iLike = j['i_like'],
        askedAt = _date(j['asked_at']),
        answeredAt = _date(j['answered_at']),
        isMine = j['is_mine'];
  bool get isSample => code.startsWith('RS-');
  int get days => daysBetween(filedAt, respondedOn ?? DateTime.now());
  int get daysSinceFiled => daysBetween(filedAt, DateTime.now());
}

class PostComment {
  final String id, author, body;
  final String? avatar;
  final bool isOfficial, isMine;
  final DateTime at;
  PostComment.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        author = j['author'],
        avatar = j['avatar'],
        body = j['body'],
        isOfficial = j['is_official'],
        isMine = j['is_mine'],
        at = _date(j['created_at'])!;
}

class CompanyTrend {
  final int departmentId, posts, open;
  final String label;
  CompanyTrend.fromJson(Map<String, dynamic> j)
      : departmentId = j['department_id'],
        label = j['label'],
        posts = j['posts'],
        open = j['open'];
}

/// RexolveX asked a company why its posts are not solved. Public, with the answer.
class CompanyNotice {
  final int id, departmentId, openPosts;
  final String company, message;
  final DateTime sentAt;
  final String? reply;
  final DateTime? repliedAt, remindedAt;
  final int reminders;
  CompanyNotice.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        departmentId = j['department_id'],
        openPosts = j['open_posts'],
        company = j['company'],
        message = j['message'],
        sentAt = _date(j['sent_at'])!,
        reply = j['reply'],
        repliedAt = _date(j['replied_at']),
        remindedAt = _date(j['reminded_at']),
        reminders = j['reminders'] ?? 0;

  /// A reminder is allowed three days after the last message.
  bool get canRemind => DateTime.now().difference(remindedAt ?? sentAt).inHours >= 72;
  int get daysWaiting => daysBetween(sentAt, repliedAt ?? DateTime.now());
}

class RedListRow {
  final int departmentId, open, total;
  final String company, sector;
  final DateTime? askedAt;
  final bool answered;
  RedListRow.fromJson(Map<String, dynamic> j)
      : departmentId = j['department_id'],
        open = j['open'],
        total = j['total'],
        company = j['company'],
        sector = j['sector'],
        askedAt = _date(j['asked_at']),
        answered = j['answered'];
}

/// What everyone can see about a user. Never the email or the full name.
class UserCard {
  final String? avatar;
  final DateTime joined;
  final int posts, solved, likes, comments;
  UserCard.fromJson(Map<String, dynamic> j)
      : avatar = j['avatar'],
        joined = _date(j['joined'])!,
        posts = j['posts'],
        solved = j['solved'],
        likes = j['likes'],
        comments = j['comments'];
}
