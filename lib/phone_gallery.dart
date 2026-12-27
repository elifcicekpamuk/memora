import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'ai_client.dart';

bool get isAndroidGallery=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;

/// Foreground-only, incremental sync. Only explicitly permitted image assets are read.
/// Sends resized JPEGs via adb reverse to the user's local computer.
class PhoneGallery {
  static const options=PermissionRequestOption(
    androidPermission:AndroidPermission(type:RequestType.image,mediaLocation:false));
  final AiClient ai;
  PhoneGallery(this.ai);

  Future<bool> sync({
    required bool request,
    required bool force,
    required void Function(Set<String>) onAllowed,
    required void Function(String) onProgress,
    required bool Function() active,
  }) async {
    if(!isAndroidGallery)return false;
    final permission=request?await PhotoManager.requestPermissionExtend(requestOption:options):
      await PhotoManager.getPermissionState(requestOption:options);
    if(!permission.hasAccess){
      onAllowed(<String>{});
      onProgress('Galeri erişim izni verilmedi. Ayarlardan değiştirebilirsin.');
      return false;
    }
    final albums=await PhotoManager.getAssetPathList(type:RequestType.image,onlyAll:true);
    final assets=<String,AssetEntity>{};
    if(albums.isNotEmpty){
      for(int page=0;;page++){
        if(!active())return false;
        final batch=await albums.first.getAssetListPaged(page:page,size:100);
        for(final asset in batch){assets[asset.id]=asset;}
        if(batch.length<100)break;
      }
    }
    if(!active())return false;
    final confirmed=await PhotoManager.getPermissionState(requestOption:options);
    if(confirmed!=permission){
      onAllowed(<String>{});
      onProgress('Galeri izni değişti. Yeniden eşitle.');
      return false;
    }
    onAllowed(assets.keys.toSet());
    final known=await ai.phoneKnown();
    var sent=0,failed=0,done=0;
    for(final asset in assets.values){
      if(!active())return false;
      final stamp='${asset.modifiedDateTime.millisecondsSinceEpoch}:${asset.createDateTime.millisecondsSinceEpoch}:${asset.width}:${asset.height}';
      if(known[asset.id]!=stamp){
        try{
          final current=await PhotoManager.getPermissionState(requestOption:options);
          if(current!=permission){
            onAllowed(<String>{});
            onProgress('Galeri izni değişti. Yeniden eşitle.');
            return false;
          }
          final w=math.max(1,asset.orientatedWidth),h=math.max(1,asset.orientatedHeight);
          final scale=math.min(1.0,1024/math.max(w,h));
          final thumbnail=await asset.thumbnailDataWithSize(
            ThumbnailSize(math.max(1,(w*scale).round()),math.max(1,(h*scale).round())),
            format:ThumbnailFormat.jpeg,quality:85);
          if(thumbnail==null||thumbnail.isEmpty)throw StateError('Unreadable image');
          if(!active())return false;
          await ai.phoneUpload(asset.id,stamp,asset.createDateTime,thumbnail);
          sent++;
        }catch(_){failed++;}
      }
      done++;
      onProgress('$done / ${assets.length} · $sent yeni · $failed okunamadı');
    }
    if(!active())return false;
    final after=await PhotoManager.getPermissionState(requestOption:options);
    if(after!=permission){
      onAllowed(<String>{});
      onProgress('Galeri izni değişti. Yeniden eşitle.');
      return false;
    }
    final removed=await ai.phoneReconcile(assets.keys.toSet());
    if(sent>0||removed>0||force)await ai.scan();
    onProgress('${assets.length} erişilebilir fotoğraf · $sent yeni · $failed başarısız');
    return true;
  }
}
