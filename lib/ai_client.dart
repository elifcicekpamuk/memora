import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'photo.dart';

class AiClient {
  static const base='http://127.0.0.1:8765';
  static const token=String.fromEnvironment('MEMORA_TOKEN');
  bool get configured=>token.isNotEmpty;
  final _http=http.Client();
  void close()=>_http.close();
  Map<String,String> get headers=>{'X-Memora-Token':token,'Content-Type':'application/json'};
  Future<Map<String,dynamic>> _request(String path,{Map<String,dynamic>? body})async{
    final uri=Uri.parse('$base$path');
    final response=await (body==null?_http.get(uri,headers:headers):_http.post(uri,headers:headers,body:jsonEncode(body))).timeout(Duration(seconds:body==null?12:240));
    final decoded=jsonDecode(utf8.decode(response.bodyBytes)) as Map<String,dynamic>;
    if(response.statusCode>=400)throw Exception(decoded['error']??'Backend error');
    return decoded;
  }
  Future<Map<String,dynamic>> status()=>_request('/status');
  Future<void> scan()async{await _request('/scan',body:{});}
  Future<List<Photo>> photos()async{
    final data=await _request('/photos');
    return (data['photos'] as List).map((item){
      final p=item as Map<String,dynamic>;
      final id=p['id'] as String;
      return Photo(id:id,title:p['title'] as String,category:p['category'] as String,
        date:DateTime.parse(p['date'] as String),tags:List<String>.from(p['tags'] as List),
        caption:p['caption'] as String,sourceId:p['source_id'] as String?,favorite:p['favorite']==true,remoteUrl:Uri.parse('$base/preview/$id').replace(queryParameters:{'token':token}).toString());
    }).toList();
  }
  Future<void> favorite(String id,bool value) async {
    await _request('/favorite',body:{'id':id,'favorite':value});
  }
  Future<Map<String,String>> phoneKnown() async {
    final data=await _request('/phone/assets');
    return Map<String,String>.from(data['assets'] as Map);
  }
  Future<void> phoneUpload(String id,String stamp,DateTime date,Uint8List bytes) async {
    await _request('/phone/upload',body:{'id':id,'stamp':stamp,'date':date.toIso8601String(),'image':base64Encode(bytes)});
  }
  Future<int> phoneReconcile(Set<String> ids) async {
    final data=await _request('/phone/reconcile',body:{'ids':ids.toList()});
    return data['deleted'] as int;
  }
  Future<List<String>> search(String query)async{
    final data=await _request('/search',body:{'query':query});
    return (data['results'] as List).map((r)=>r['id'] as String).toList();
  }
}
