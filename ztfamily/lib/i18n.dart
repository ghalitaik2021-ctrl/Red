import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App language: 'ar' (العربية) or 'fr' (Français).
final lang = ValueNotifier<String>('ar');

Future<void> loadLang() async {
  final p = await SharedPreferences.getInstance();
  lang.value = p.getString('lang') ?? 'ar';
  _toNative();
}

Future<void> setLang(String l) async {
  lang.value = l;
  final p = await SharedPreferences.getInstance();
  await p.setString('lang', l);
  _toNative();
}

void _toNative() {
  try {
    const MethodChannel('zt/guard').invokeMethod('setLang', {'lang': lang.value});
  } catch (_) {}
}

/// Translates an Arabic text (the key) to the current language.
/// `{0}`, `{1}` are replaced by [args].
String tr(String ar, [List<Object?> args = const []]) {
  var s = lang.value == 'fr' ? (_fr[ar] ?? ar) : ar;
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Status notes sent by the child's phone are joined with " • ".
String trNote(String note) => note.split(' • ').map(tr).join(' • ');

const _fr = <String, String>{
  'هاد التليفون ديال شكون؟': 'À qui appartient ce téléphone ?',
  'الأب ولا الأم': 'Parent',
  'كتحكم من هنا فتليفون الولد': 'Vous contrôlez le téléphone de l’enfant d’ici',
  'الولد': 'Enfant',
  'هاد التليفون غيكون محمي ومراقب': 'Ce téléphone sera protégé et surveillé',
  'سماح': 'Autoriser',
  'حماية تليفون الولد': 'Protection du téléphone enfant',
  'عطي هاد الأذونات باش تخدم الحماية مزيان:': 'Accordez ces autorisations pour que la protection fonctionne :',
  'الإشعارات': 'Notifications',
  'باش تبان حالة الحماية فوق': 'Pour afficher l’état de la protection',
  'فلترة الأنترنيت (VPN)': 'Filtrage Internet (VPN)',
  'كتحجب المواقع الإباحية وكتقطع الأنترنيت فالوقت': 'Bloque les sites pour adultes et coupe Internet aux heures choisies',
  'منع حذف التطبيق': 'Empêcher la désinstallation',
  'الولد ما يقدرش يمسح التطبيق': 'L’enfant ne peut pas supprimer l’application',
  'البطارية': 'Batterie',
  'باش ما يطفيش التليفون الحماية': 'Pour que le téléphone n’arrête pas la protection',
  'نصيحة (اختياري ولكن مزيانة)': 'Conseil (facultatif mais recommandé)',
  'فإعدادات VPN، ورك على ⚙️ حدا ZT Family وشعل «VPN دائما شغال» و«حظر الاتصالات بدون VPN».':
      'Dans les paramètres VPN, appuyez sur ⚙️ à côté de ZT Family et activez « VPN permanent » et « Bloquer les connexions sans VPN ».',
  'حل': 'Ouvrir',
  'شعل الحماية': 'Activer la protection',
  'رجوع': 'Retour',
  'الرمز السري ديال الوالدين': 'Code secret des parents',
  'إلغاء': 'Annuler',
  'دخول': 'Entrer',
  'الرمز غالط': 'Code incorrect',
  'توقيف الحماية': 'Arrêter la protection',
  'واش بغيتي توقف الحماية وتمسح الربط مع تليفون الوالدين؟ من بعد تقدر تمسح التطبيق.':
      'Arrêter la protection et supprimer la liaison avec le téléphone des parents ? Vous pourrez ensuite désinstaller l’application.',
  'لا': 'Non',
  'وقف الحماية': 'Arrêter la protection',
  'الوالدين': 'Parents',
  'الحماية ناقصة': 'Protection incomplète',
  'الفلترة (VPN) طافية': 'Le filtrage (VPN) est désactivé',
  'صلاحية منع الحذف طافية': 'La protection contre la suppression est désactivée',
  'صلح': 'Corriger',
  'دخل هاد الرمز فتطبيق الوالدين:': 'Entrez ce code dans l’application des parents :',
  'الرمز صالح 30 دقيقة': 'Code valable 30 minutes',
  'رمز جديد': 'Nouveau code',
  'الأنترنيت مقطوع': 'Internet coupé',
  'التليفون محمي': 'Téléphone protégé',
  'الاستعمال اليوم': 'Utilisation aujourd’hui',
  '{0} من {1}': '{0} sur {1}',
  'زيد ولد': 'Ajouter un enfant',
  'فتح ZT Family فتليفون الولد، اختار «الولد» وشعل الحماية، غيبان ليك رمز ديال 6 أرقام.':
      'Ouvrez ZT Family sur le téléphone de l’enfant, choisissez « Enfant » et activez la protection : un code à 6 chiffres s’affiche.',
  'سمية الولد': 'Prénom de l’enfant',
  'الرمز (6 أرقام)': 'Code (6 chiffres)',
  'رمز سري ديالك': 'Votre code secret',
  'باش ما يقدرش الولد يوقف الحماية بلاه': 'Pour que l’enfant ne puisse pas arrêter la protection sans lui',
  'دخل الرمز ديال 6 أرقام ورمز سري فيه 4 أرقام على الأقل':
      'Entrez le code à 6 chiffres et un code secret d’au moins 4 chiffres',
  'الرمز غالط ولا سالا الوقت ديالو': 'Code incorrect ou expiré',
  'ربط': 'Lier',
  'ولادي': 'Mes enfants',
  'بدل نوع التليفون': 'Changer le type de téléphone',
  'ما زال ما زدتي حتى ولد.\nورك على «زيد ولد» لتحت.':
      'Aucun enfant ajouté.\nAppuyez sur « Ajouter un enfant » en bas.',
  'متصل': 'En ligne',
  'غير متصل': 'Hors ligne',
  'الأنترنيت خدام': 'Internet actif',
  'اليوم: {0}': 'Aujourd’hui : {0}',
  '⚠️ الحماية ناقصة': '⚠️ Protection incomplète',
  'رمز سري جديد': 'Nouveau code secret',
  'حفظ': 'Enregistrer',
  'تبدل الرمز السري': 'Code secret modifié',
  'حيد هاد الولد': 'Retirer cet enfant',
  'غادي تحيد الربط وتتوقف القواعد. باش تحيد التطبيق من تليفونو، دخل الرمز السري فيه ووقف الحماية.':
      'La liaison sera supprimée et les règles arrêtées. Pour retirer l’application de son téléphone, entrez le code secret dessus et arrêtez la protection.',
  'حيد': 'Retirer',
  'بدل السمية': 'Changer le prénom',
  'بدل الرمز السري': 'Changer le code secret',
  '⚠️ الحماية ناقصة فتليفون الولد': '⚠️ Protection incomplète sur le téléphone de l’enfant',
  'شي حاجة طافية': 'Quelque chose est désactivé',
  'وقت زايد باقي: {0}': 'Temps supplémentaire restant : {0}',
  'التليفون متصل دابا': 'Le téléphone est en ligne',
  'التليفون ما زال ما تصلش': 'Le téléphone ne s’est pas encore connecté',
  'آخر اتصال: {0}': 'Dernière connexion : {0}',
  'الاستعمال اليوم: {0} من {1}': 'Utilisation aujourd’hui : {0} sur {1}',
  'الاستعمال اليوم: {0}': 'Utilisation aujourd’hui : {0}',
  'رجع الأنترنيت': 'Internet rétabli',
  'تقطع الأنترنيت': 'Internet coupé',
  'رجع ليه الأنترنيت': 'Rétablir Internet',
  'قطع الأنترنيت دابا': 'Couper Internet maintenant',
  'عطيه وقت زايد (حتى فوقت النعاس):': 'Donner du temps en plus (même à l’heure du coucher) :',
  'تعطا ليه {0}': '{0} accordé(es)',
  'تحيد الوقت الزايد': 'Temps supplémentaire retiré',
  'حيد الوقت الزايد': 'Retirer le temps en plus',
  'وقت النعاس': 'Heure du coucher',
  'الأنترنيت كيتقطع بوحدو فهاد الوقت كل نهار': 'Internet est coupé automatiquement chaque jour à ces heures',
  'من {0}': 'De {0}',
  'حتى {0}': 'À {0}',
  'الوقت المسموح فالنهار': 'Temps autorisé par jour',
  'ملي يسالي، الأنترنيت كيتقطع حتى لغدا': 'Une fois écoulé, Internet est coupé jusqu’au lendemain',
  'بلا حد': 'Sans limite',
  'المواقع الإباحية محجوبة ديما': 'Sites pour adultes toujours bloqués',
  'والبحث الآمن مفعّل فـ Google و YouTube': 'Et recherche sécurisée activée sur Google et YouTube',
  'ما كاينش الاتصال بالأنترنيت': 'Pas de connexion Internet',
  'مشكل فالسيرفر ({0})': 'Erreur serveur ({0})',
  'اللغة': 'Langue',
  // Reasons and notes sent by the child's phone
  'الوالدين قطعو الأنترنيت': 'Les parents ont coupé Internet',
  'تبدلات إعدادات DNS فالتليفون': 'Les réglages DNS du téléphone ont été modifiés',
  'سالا الوقت ديال اليوم': 'Le temps du jour est écoulé',
  'الحماية تطفات من الإعدادات ديال التليفون': 'La protection a été désactivée dans les paramètres du téléphone',
  'الحماية (VPN) طافية': 'La protection (VPN) est désactivée',
  'صلاحية منع الحذف (المسؤول) تحيدات': 'L’autorisation anti-suppression (administrateur) a été retirée',
  'تبدل «DNS خاص» فالإعدادات، الأنترنيت تقطع': '« DNS privé » modifié dans les paramètres : Internet coupé',
};
