import '../supabase.dart';

/// Injectable Edge Function boundary. Tests provide a fake; production uses
/// the authenticated Supabase client so provider keys stay server-side.
typedef EdgeInvoker = Future<Map<String, dynamic>> Function(
  String functionName,
  Map<String, dynamic> body,
);

Future<Map<String, dynamic>> supabaseEdgeInvoke(
  String functionName,
  Map<String, dynamic> body,
) async {
  final response = await Supa.client.functions.invoke(functionName, body: body);
  final data = response.data;
  if (data is Map) return Map<String, dynamic>.from(data);
  return <String, dynamic>{};
}
