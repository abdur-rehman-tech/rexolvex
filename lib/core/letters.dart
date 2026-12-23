import 'models.dart';

/// Ready escalation letters, built only from facts the citizen entered.
class Letters {
  static String reminder(Department d, CompanyNotice n) => 'To: ${d.name}\n\n'
      'On ${niceDate(n.sentAt)} we asked you about ${plural(n.openPosts, 'unsolved complaint')} on RexolveX. We have not received an answer for ${plural(n.daysWaiting, 'day')}.\n\n'
      'Our first message was:\n\n${n.message.trim()}\n\n'
      'Please send your answer. It will be shown next to these posts.\n\nRexolveX team';

  /// Message from the RexolveX team to a company. Facts only.
  static String company(Department d, List<Post> open) {
    final b = StringBuffer()
      ..writeln('To: ${d.name}')
      ..writeln()
      ..writeln('${open.length == 1 ? 'One complaint' : '${open.length} complaints'} about you on RexolveX ${open.length == 1 ? 'is' : 'are'} still not solved, according to the people who posted ${open.length == 1 ? 'it' : 'them'}.')
      ..writeln();
    for (final p in open.take(10)) {
      b.writeln('${p.code}: ${p.title} (${p.city}, complained on ${niceDate(p.filedAt)}, ${plural(p.daysSinceFiled, 'day')} ago)');
    }
    if (open.length > 10) b.writeln('and ${open.length - 10} more.');
    b
      ..writeln()
      ..writeln('Please tell us why these are not solved and when they will be. People following these posts can see that we asked you. Your answer will be shown next to them.')
      ..writeln()
      ..write('RexolveX team');
    return b.toString();
  }

  static String english({required Complaint c, required Department d, required Portal filedOn, required Portal to, required City city, required String name}) {
    final b = StringBuffer()
      ..writeln('To: ${to.name}')
      ..writeln('Date: ${niceDate(DateTime.now())}')
      ..writeln()
      ..writeln('Subject: Unresolved complaint against ${d.name}')
      ..writeln()
      ..writeln('Respected Sir/Madam,')
      ..writeln()
      ..writeln('I filed a complaint against ${d.name} through ${filedOn.name} on ${niceDate(c.filedAt)}.'
          '${c.ticketNo == null ? '' : ' The reference number is ${c.ticketNo}.'}')
      ..writeln()
      ..writeln(_situation(c))
      ..writeln()
      ..writeln('Details of the problem: ${c.description}')
      ..writeln()
      ..writeln('Location: ${c.area}, ${city.name}')
      ..writeln()
      ..writeln('I request you to look into this matter, direct the department to resolve it, and inform me of the outcome in writing. '
          'Proof of my original complaint is attached.')
      ..writeln()
      ..writeln('Yours sincerely,')
      ..writeln(name)
      ..write('Contact number: ____________________');
    return b.toString();
  }

  static String _situation(Complaint c) {
    if (c.noReply) {
      final late = c.isOverdue ? ' The published response time of ${c.responseDays} days has passed.' : '';
      return '${plural(c.daysOpen, 'day')} have passed and I have not received a reply.$late';
    }
    final closed = c.departmentStatus == 'closed' ? 'marked my complaint closed' : 'replied to my complaint';
    return 'The department $closed on ${niceDate(c.respondedOn!)}, but the problem has not been fully resolved.';
  }

  static const _urduMonths = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];
  static String _urduDate(DateTime d) => '${d.day} ${_urduMonths[d.month - 1]} ${d.year}';

  /// Keeps English words in the right order inside Urdu text.
  static String _keep(String s) => '\u2068$s\u2069';

  static String urdu({required Complaint c, required Department d, required Portal filedOn, required Portal to, required City city, required String name}) {
    String situation;
    if (c.noReply) {
      situation = '${c.daysOpen} دن گزر چکے ہیں لیکن مجھے کوئی جواب نہیں ملا۔'
          '${c.isOverdue ? ' جواب کے لیے مقررہ ${c.responseDays} دن کی مدت بھی ختم ہو چکی ہے۔' : ''}';
    } else {
      situation = 'محکمے نے ${_urduDate(c.respondedOn!)} کو ${c.departmentStatus == 'closed' ? 'شکایت بند کر دی' : 'جواب دیا'}، لیکن مسئلہ مکمل طور پر حل نہیں ہوا۔';
    }
    return [
      'بخدمت جناب: ${_keep(to.name)}',
      'تاریخ: ${_urduDate(DateTime.now())}',
      '',
      'عنوان: ${_keep(d.name)} کے خلاف حل نہ ہونے والی شکایت',
      '',
      'جنابِ عالی!',
      '',
      'گزارش ہے کہ میں نے ${_urduDate(c.filedAt)} کو ${_keep(filedOn.name)} کے ذریعے ${_keep(d.name)} کے خلاف شکایت درج کروائی تھی۔${c.ticketNo == null ? '' : ' شکایت نمبر: ${_keep(c.ticketNo!)}'}',
      '',
      situation,
      '',
      'مسئلے کی تفصیل: ${_keep(c.description)}',
      '',
      'مقام: ${_keep(c.area)}، ${_keep(city.name)}',
      '',
      'آپ سے درخواست ہے کہ اس معاملے کا نوٹس لیا جائے، محکمے کو مسئلہ حل کرنے کی ہدایت کی جائے اور مجھے نتیجے سے تحریری طور پر آگاہ کیا جائے۔ اصل شکایت کا ثبوت ساتھ منسلک ہے۔',
      '',
      'العارض',
      name,
      'رابطہ نمبر: ____________________',
    ].join('\n');
  }

  static String followUp({required Complaint c, required Department d}) => 'Assalam o Alaikum. I am following up on my complaint'
      '${c.ticketNo == null ? '' : ' (reference ${c.ticketNo})'} filed on ${niceDate(c.filedAt)} with ${d.shortName}. '
      '${c.noReply ? '${plural(c.daysOpen, 'day')} have passed without a reply. ' : 'The problem is still not resolved. '}'
      'Please tell me the current status and when it will be fixed. Thank you.';
}
