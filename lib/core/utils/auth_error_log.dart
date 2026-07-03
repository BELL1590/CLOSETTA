import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Auth / DB / Edge Function 系の失敗を握りつぶさずに出力する共通ロガー（原因調査用）。
///
/// - Supabase [AuthException] は message / statusCode
/// - [PostgrestException]（RLS・トリガ由来）は message / code / details / hint
/// - [FunctionException]（Edge Function）は status / details
/// - それ以外は toString()
/// を出し、続けて StackTrace も出す。
///
/// 秘密情報は出さない：例外オブジェクトのみを整形し、password / access_token /
/// idToken / nonce は引数に受け取らない（呼び出し側でも渡さないこと）。
void logAuthError(String prefix, Object error, StackTrace stack) {
  final String detail;
  if (error is AuthException) {
    detail = 'AuthException: ${error.message} '
        '(statusCode: ${error.statusCode}, code: ${error.code})';
  } else if (error is PostgrestException) {
    detail = 'PostgrestException: ${error.message} '
        '(code: ${error.code}, details: ${error.details}, hint: ${error.hint})';
  } else if (error is FunctionException) {
    detail = 'FunctionException: status=${error.status}, '
        'details=${error.details}';
  } else {
    detail = error.toString();
  }
  debugPrint('$prefix $detail');
  debugPrint('$prefix stackTrace:\n$stack');
}
