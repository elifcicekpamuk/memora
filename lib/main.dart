import 'dart:async';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'photo.dart';
import 'ai_client.dart';
import 'phone_gallery.dart';

const _bg=Color(0xfff8f6fb);
const _ink=Color(0xff2c2638);
const _muted=Color(0xff786f87);
const _purple=Color(0xff72539a);
const _light=Color(0xffeee7f7);
const _line=Color(0xffe7e1ee);
const _mimo='assets/images/mimo.png';
const _grid='assets/images/demo_grid.png';

void main()=>runApp(const MemoraApp());
class MemoraApp extends StatelessWidget {
  const MemoraApp({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'Memora',debugShowCheckedModeBanner:false,
    theme:ThemeData(useMaterial3:true,scaffoldBackgroundColor:_bg,
      colorScheme:ColorScheme.fromSeed(seedColor:_purple),
      textTheme:const TextTheme(bodyMedium:TextStyle(color:_ink,fontSize:14),bodyLarge:TextStyle(color:_ink,fontSize:16)),
      inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:Colors.white,
        contentPadding:const EdgeInsets.symmetric(horizontal:18,vertical:16),
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:_line)),
        enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:_line))),
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(backgroundColor:_purple,foregroundColor:Colors.white,padding:const EdgeInsets.symmetric(horizontal:18,vertical:15),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14))))),
    home:const GalleryShell());
}
Widget mascot(double size)=>Image.asset(_mimo,width:size,height:size,fit:BoxFit.contain,semanticLabel:'Mimo');
Widget subtitle(String text)=>Text(text,style:const TextStyle(fontSize:14,color:_muted,height:1.5));
Widget title(String text,{double size=30})=>Text(text,style:TextStyle(fontSize:size,fontWeight:FontWeight.w800,letterSpacing:-1.1,color:_ink,height:1.15));
Widget surface(Widget child,{EdgeInsetsGeometry padding=const EdgeInsets.all(20)})=>Container(padding:padding,decoration:BoxDecoration(color:Colors.white,border:Border.all(color:_line),borderRadius:BorderRadius.circular(20)),child:child);
String dateLabel(DateTime d)=>'${d.day.toString().padLeft(2,'0')}.${d.month.toString().padLeft(2,'0')}.${d.year}';

/// Each sample is one cell in a 3×3 contact sheet; only that cell is displayed.
class PhotoImage extends StatelessWidget {
  final Photo photo;
  final bool full;
  const PhotoImage(this.photo,{super.key,this.full=false});
  @override Widget build(BuildContext context)=>AspectRatio(aspectRatio:1,child:ClipRect(child:
    photo.remoteUrl!=null?Image.network(photo.remoteUrl!,fit:full?BoxFit.contain:BoxFit.cover,errorBuilder:(_,__,___)=>const Center(child:Icon(Icons.broken_image_outlined))):
    photo.bytes!=null?Image.memory(photo.bytes!,fit:full?BoxFit.contain:BoxFit.cover,errorBuilder:(_,__,___)=>const Center(child:Icon(Icons.broken_image_outlined))):
    LayoutBuilder(builder:(context,c){
      final cell=c.maxWidth;
      final i=photo.tile??0;
      return Stack(clipBehavior:Clip.hardEdge,children:[Positioned(
        left:-(i%3)*cell,top:-(i~/3)*cell,width:cell*3,height:cell*3,
        child:Image.asset(_grid,fit:BoxFit.fill,filterQuality:FilterQuality.medium))]);
    })));
}

class GalleryShell extends StatefulWidget {
  const GalleryShell({super.key});
  @override State<GalleryShell> createState()=>_GalleryShellState();
}
class _GalleryShellState extends State<GalleryShell> with WidgetsBindingObserver {
  List<Photo> photos=demoPhotos();
  int page=0;
  String filter='Tümü';
  String query='';
  bool newest=true, importing=false;
  final searchController=TextEditingController();
  final ai=AiClient();
  Timer? timer;
  Map<String,dynamic>? aiStatus;
  bool polling=false, searching=false, startingScan=false;
  int requestId=0, lastIndexed=-1,lastRevision=-1;
  bool phoneSyncing=false,phoneStarted=false,foreground=true;
  DateTime? lastPhoneSync;
  Set<String> allowedAssets={};
  String phoneMessage='';
  final favoritePending=<String>{};
  bool get phoneMode=>isAndroidGallery&&aiStatus?['phone']==true;
  List<String>? aiResults;
  String? aiError;
  bool get connected=>aiStatus!=null;
  bool get ready=>aiStatus?['ready']==true;
  bool get scanning=>aiStatus?['scanning']==true;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if(ai.configured){refresh();timer=Timer.periodic(const Duration(seconds:4),(_)=>refresh());}
  }
  Future<void> refresh({bool force=false})async{
    if(!ai.configured||polling)return;
    polling=true;
    try{
      final status=await ai.status();
      final indexed=status['indexed'] as int;
      final revision=status['revision'] as int? ?? 0;
      final changed=force||revision!=lastRevision||indexed!=lastIndexed||aiStatus?['scanning']==true&&status['scanning']==false;
      final remote=changed?await ai.photos():null;
      if(!mounted)return;
      setState((){
        aiStatus=status;
        if(remote!=null){
          final local=photos.where((p)=>!p.remote&&(remote.isEmpty||!p.demo)).toList();
          photos=[...local,...remote];
          lastIndexed=indexed;lastRevision=revision;
        }
      });
      if(phoneMode&&ready&&!scanning&&!phoneSyncing&&foreground&&
          (lastPhoneSync==null||DateTime.now().difference(lastPhoneSync!).inSeconds>=60)){
        unawaited(syncPhone(request:false,force:!phoneStarted));
      }
    }catch(_){if(mounted)setState(()=>aiStatus=null);}
    finally{polling=false;}
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    foreground=state==AppLifecycleState.resumed;
    if(!foreground&&mounted&&isAndroidGallery)setState(()=>allowedAssets={});
    if(foreground&&mounted&&isAndroidGallery){lastPhoneSync=null;unawaited(refresh(force:true));}
  }
  Future<void> syncPhone({required bool request,required bool force})async{
    if(!phoneMode||!ready||phoneSyncing||scanning||!foreground)return;
    lastPhoneSync=DateTime.now();
    setState(()=>phoneSyncing=true);
    try{
      final ok=await PhoneGallery(ai).sync(request:request,force:force,
        onAllowed:(ids){if(mounted)setState(()=>allowedAssets=ids);},
        onProgress:(message){if(mounted)setState(()=>phoneMessage=message);},
        active:()=>mounted&&foreground);
      if(ok)phoneStarted=true;
    }catch(_){if(mounted)setState(()=>phoneMessage='Telefon eşitlemesi başarısız. USB bağlantısını ve backend’i kontrol et.');}
    finally{if(mounted){setState(()=>phoneSyncing=false);unawaited(refresh(force:true));}}
  }
  Future<void> startScan()async{
    if(phoneMode){await syncPhone(request:true,force:true);return;}
    if(startingScan||scanning||!ready)return;
    setState(()=>startingScan=true);
    try{await ai.scan();await refresh(force:true);}
    catch(_){if(mounted)notice('Tarama başlatılamadı. Ollama ve backend terminalini kontrol et.');}
    finally{if(mounted)setState(()=>startingScan=false);}
  }
  void resetSearch(){
    requestId++;searching=false;aiResults=null;aiError=null;
  }

  final navLabels=['Ana sayfa','Galeri','Koleksiyonlar','Favoriler','Ayarlar'];
  final navIcons=[Icons.home_outlined,Icons.photo_library_outlined,Icons.grid_view_rounded,Icons.favorite_border,Icons.settings_outlined];
  final suggestions=['Deniz kenarında yaz','Kedi','Arkadaşlarla gün batımı','Bordo kombin'];
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);timer?.cancel();ai.close();searchController.dispose();super.dispose();}
  void select(int index){setState((){resetSearch();page=index;filter='Tümü';query='';searchController.clear();});}
  Future<void> search(String q)async{
    setState((){resetSearch();page=1;filter='Tümü';query=q.trim();searchController.text=q;});
    if(q.trim().isEmpty||!ai.configured)return;
    if(!ready||scanning||phoneSyncing||lastIndexed<=0){
      setState(()=>aiError='AI araması için modelin hazır ve klasörün indekslenmiş olması gerekiyor.');return;
    }
    final id=requestId;
    setState(()=>searching=true);
    try{
      final result=await ai.search(q.trim());
      if(mounted&&id==requestId)setState(()=>aiResults=result);
    }catch(_){
      if(mounted&&id==requestId)setState(()=>aiError='AI araması başarısız oldu. Backend bağlantısını kontrol et.');
    }finally{if(mounted&&id==requestId)setState(()=>searching=false);}
  }
  void openCollection(String category){setState((){resetSearch();page=1;filter=category;query='';searchController.clear();});}
  void update(Photo p)=>setState(()=>photos=photos.map((x)=>x.id==p.id?p:x).toList());
  Future<bool> toggle(Photo p)async{
    if(favoritePending.contains(p.id))return false;
    if(!p.remote){update(p.copyWith(favorite:!p.favorite));return true;}
    favoritePending.add(p.id);
    try{
      await ai.favorite(p.id,!p.favorite);
      if(mounted)update(p.copyWith(favorite:!p.favorite));
      return true;
    }catch(_){if(mounted)notice('Favori kaydedilemedi.');return false;}
    finally{favoritePending.remove(p.id);}
  }
  void notice(String message){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));}
  Future<void> importPhotos()async{
    if(importing)return;
    setState(()=>importing=true);
    try{
      final result=await FilePicker.platform.pickFiles(type:FileType.image,allowMultiple:true,withData:true);
      if(result==null||!mounted)return;
      final newPhotos=<Photo>[];
      var used=photos.fold<int>(0,(n,p)=>n+(p.bytes?.length??0));
      for(final f in result.files){
        final bytes=f.bytes;
        if(bytes==null||bytes.length>15*1024*1024||used+bytes.length>80*1024*1024)continue;
        final ext=(f.extension??'').toLowerCase();
        if(!['jpg','jpeg','png','webp','gif','bmp'].contains(ext))continue;
        used+=bytes.length;
        newPhotos.add(Photo(id:'import_${DateTime.now().microsecondsSinceEpoch}_${newPhotos.length}',title:f.name,category:'Diğer',date:DateTime.now(),tags:[],bytes:bytes));
      }
      setState((){resetSearch();photos=[...newPhotos,...photos];page=1;filter='Tümü';query='';searchController.clear();});
      notice('${newPhotos.length} fotoğraf eklendi. ${result.files.length-newPhotos.length} atlandı.');
    }catch(e){if(mounted)notice('Fotoğraf seçilemedi. Tekrar dene.');}
    finally{if(mounted)setState(()=>importing=false);}
  }
  List<Photo> get sorted {
    final list=photos.where((p)=>!p.remote||!isAndroidGallery||(phoneMode&&allowedAssets.contains(p.sourceId))).toList();list.sort((a,b)=>newest?b.date.compareTo(a.date):a.date.compareTo(b.date));return list;
  }
  Future<void> showPhoto(Photo initial)async{
    Photo current=initial;
    await showDialog<void>(context:context,builder:(context)=>StatefulBuilder(builder:(ctx,setDialog){
      final w=MediaQuery.sizeOf(ctx).width;
      return Dialog(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(24)),child:ConstrainedBox(
        constraints:BoxConstraints(maxWidth:w>750?650:420),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Expanded(child:title(current.title,size:22)),IconButton(tooltip:'Kapat',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close))]),
          const SizedBox(height:10),ClipRRect(borderRadius:BorderRadius.circular(16),child:PhotoImage(current,full:true)),
          const SizedBox(height:12),subtitle(current.demo?'Örnek fotoğraf · ${dateLabel(current.date)}':current.remote?'AI analizli fotoğraf · ${dateLabel(current.date)}':'İçe aktarıldı · ${dateLabel(current.date)}'),
          if(current.caption!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(current.caption!)),
          const SizedBox(height:8),Wrap(spacing:7,runSpacing:6,children:[Chip(label:Text(current.category)),for(final t in current.tags)Chip(label:Text(t))]),
          const SizedBox(height:8),Wrap(spacing:8,runSpacing:8,children:[
            FilledButton.tonalIcon(onPressed:()async{final ok=await toggle(current);if(ok&&ctx.mounted){current=current.copyWith(favorite:!current.favorite);setDialog((){});}},icon:Icon(current.favorite?Icons.favorite:Icons.favorite_border),label:Text(current.favorite?'Favoriden çıkar':'Favoriye ekle')),
            if(!current.remote)OutlinedButton.icon(onPressed:()async{
              final edited=await editPhoto(current);
              if(edited!=null&&mounted&&ctx.mounted){current=edited;update(current);setDialog((){});}
            },icon:const Icon(Icons.edit_outlined),label:const Text('Etiketleri düzenle')),
            if(!current.remote)TextButton.icon(onPressed:()async{
              final ok=await showDialog<bool>(context:ctx,builder:(c)=>AlertDialog(title:const Text('Galeriden kaldır?'),content:const Text('Orijinal dosya cihazından silinmez.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Kaldır'))]));
              if(ok==true&&mounted&&ctx.mounted){setState(()=>photos=photos.where((p)=>p.id!=current.id).toList());Navigator.pop(ctx);}
            },icon:const Icon(Icons.delete_outline),label:const Text('Kaldır')),
          ]),
        ])),
      ));
    }));
  }
  Future<Photo?> editPhoto(Photo p)=>showDialog<Photo>(context:context,builder:(_)=>EditPhotoDialog(photo:p));

  @override Widget build(BuildContext context){
    final desktop=MediaQuery.sizeOf(context).width>=960;
    return Scaffold(
      body:SafeArea(child:Row(children:[
        if(desktop)sidebar(),
        Expanded(child:Column(children:[
          topbar(desktop),
          Expanded(child:SingleChildScrollView(key:ValueKey(page),padding:EdgeInsets.fromLTRB(desktop?32:16,22,desktop?32:16,30),
            child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1250),child:LayoutBuilder(builder:(context,c){
              switch(page){case 1:return gallery(c.maxWidth);case 2:return collections(c.maxWidth);case 3:return favorites(c.maxWidth);case 4:return settings();default:return home(c.maxWidth);}
            }))))),
        ])),
      ])),
      bottomNavigationBar:desktop?null:NavigationBar(
        selectedIndex:page,onDestinationSelected:select,backgroundColor:Colors.white,indicatorColor:_light,
        destinations:[for(int i=0;i<navLabels.length;i++)NavigationDestination(icon:Icon(navIcons[i]),label:i==0?'Ana sayfa':navLabels[i])]),
    );
  }
  Widget brand()=>Row(mainAxisSize:MainAxisSize.min,children:[
    mascot(49),const SizedBox(width:5),const Text('memora.',style:TextStyle(fontWeight:FontWeight.w900,fontSize:29,color:_purple,letterSpacing:-1.5))]);
  Widget sidebar()=>Container(width:230,color:Colors.white,padding:const EdgeInsets.fromLTRB(18,22,18,22),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      brand(),const SizedBox(height:40),
      for(int i=0;i<navLabels.length;i++)Padding(padding:const EdgeInsets.only(bottom:6),child:Material(color:page==i?_light:Colors.transparent,borderRadius:BorderRadius.circular(13),
        child:InkWell(borderRadius:BorderRadius.circular(13),onTap:()=>select(i),child:Padding(padding:const EdgeInsets.symmetric(vertical:14,horizontal:12),child:Row(children:[
          Icon(navIcons[i],color:page==i?_purple:_muted,size:21),const SizedBox(width:12),Text(navLabels[i],style:TextStyle(color:page==i?_purple:_ink,fontWeight:page==i?FontWeight.w700:FontWeight.w500))]))))),
      const Spacer(),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:_light,borderRadius:BorderRadius.circular(18)),child:Column(children:[
        mascot(87),const Text('Mimo yanında!',style:TextStyle(color:_ink,fontWeight:FontWeight.bold)),const SizedBox(height:4),const Text('Anılarını yeniden keşfet.',textAlign:TextAlign.center,style:TextStyle(fontSize:12,color:_muted)),
        TextButton(onPressed:()=>select(0),child:const Text('Aramaya başla')),
      ])),
    ]));
  Widget topbar(bool desktop)=>Container(color:Colors.white,padding:EdgeInsets.fromLTRB(desktop?32:12,11,desktop?32:12,11),child:Row(children:[
    if(!desktop)brand()else title(navLabels[page],size:21),
    const Spacer(),
    if(desktop)Padding(padding:const EdgeInsets.only(right:16),child:subtitle('${sorted.length} fotoğraf')),
    FilledButton.icon(onPressed:importing?null:importPhotos,icon:importing?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.add_photo_alternate_outlined,size:19),label:Text(desktop?'Önizleme ekle':'Ekle')),
  ]));
  Widget searchBox({bool hero=false})=>TextField(controller:searchController,
    onSubmitted:search,onChanged:hero||ai.configured?null:(value)=>setState(()=>query=value),
    textInputAction:TextInputAction.search,
    decoration:InputDecoration(prefixIcon:const Icon(Icons.search,color:_purple),hintText:'Örn. deniz kenarında yaz fotoğrafları',
      suffixIcon:IconButton(tooltip:'Ara',onPressed:()=>search(searchController.text),icon:const Icon(Icons.arrow_forward_rounded,color:_purple))));
  Widget home(double width){
    final wide=width>=650;
    final heroText=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.auto_awesome,color:_purple,size:20),const SizedBox(width:8),const Text('Mimo ile fotoğraf ara',style:TextStyle(color:_purple,fontWeight:FontWeight.w700))]),
      const SizedBox(height:12),title('Bir anı, bir cümle kadar yakın.',size:wide?38:28),
      const SizedBox(height:10),subtitle('Hatırladığın şeyi yaz, Memora ilgili fotoğrafları bulmana yardımcı olsun.'),
      const SizedBox(height:18),searchBox(hero:true),const SizedBox(height:10),
      Text(ai.configured?'AI araması indekslenmiş klasör fotoğraflarında çalışır.':'Önizleme: örnek etiketler ve dosya adlarıyla arama.',style:const TextStyle(fontSize:12,color:_muted)),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      title('Anılarını yeniden keşfet',size:32),const SizedBox(height:6),subtitle('Tüm fotoğrafların, hikâyelerin ve küçük anların tek bir yerde.'),const SizedBox(height:22),
      Container(padding:EdgeInsets.all(wide?26:18),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xffe9def9),Color(0xfff8edeb)]),borderRadius:BorderRadius.circular(24)),child:wide?
        Row(children:[Expanded(flex:3,child:heroText),const SizedBox(width:20),Expanded(flex:2,child:mascot(235))]):
        Column(children:[mascot(145),heroText])),
      const SizedBox(height:15),
      aiPanel(),
      const SizedBox(height:15),
      Wrap(spacing:8,runSpacing:8,children:[for(final q in suggestions)ActionChip(avatar:const Icon(Icons.auto_awesome_outlined,size:16,color:_purple),label:Text(q),backgroundColor:Colors.white,side:const BorderSide(color:_line),onPressed:()=>search(q))]),
      const SizedBox(height:28),
      section('Son fotoğraflar',action:TextButton(onPressed:()=>select(1),child:const Text('Tümünü gör →'))),
      const SizedBox(height:12),if(sorted.isEmpty)empty('Henüz fotoğraf yok','Fotoğraf ekleyerek galerini oluşturmaya başla.')else photoGrid(sorted.take(8).toList(),width),
      const SizedBox(height:25),section('Koleksiyonlar',action:TextButton(onPressed:()=>select(2),child:const Text('Tümünü gör →'))),const SizedBox(height:12),
      collectionGrid(width,limit:4),
    ]);
  }
  Widget section(String label,{Widget? action})=>Row(children:[Expanded(child:title(label,size:23)),if(action!=null)action]);
  Widget gallery(double width){
    var shown=filter=='Tümü'?sorted:sorted.where((p)=>p.category==filter).toList();
    if(query.trim().isNotEmpty){
      if(!ai.configured){shown=searchPhotos(shown,query);}
      else if(aiResults!=null){
        final byId={for(final p in shown)p.id:p};
        shown=[for(final id in aiResults!)if(byId.containsKey(id))byId[id]!];
      }else{shown=[];}
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      title(query.isEmpty?'Tüm fotoğraflar':'Arama sonuçları',size:30),const SizedBox(height:6),
      subtitle(query.isEmpty?'Fotoğraflarını keşfet, düzenle ve favorilerine ekle.':'“$query” · ${ai.configured?'AI anlamsal sıralama':'Yerel etiket ve dosya adı araması'}'),
      const SizedBox(height:18),searchBox(),const SizedBox(height:14),
      Wrap(spacing:7,runSpacing:7,children:[for(final c in ['Tümü',...categories])ChoiceChip(label:Text(c),selected:filter==c,onSelected:(_)=>setState(()=>filter=c),selectedColor:_light)]),
      const SizedBox(height:16),Row(children:[Expanded(child:subtitle('${shown.length} fotoğraf')),if(aiResults==null)TextButton.icon(onPressed:()=>setState(()=>newest=!newest),icon:const Icon(Icons.sort),label:Text(newest?'En yeni':'En eski'))]),
      const SizedBox(height:10),
      if(searching)surface(Column(children:[mascot(100),const LinearProgressIndicator(),const SizedBox(height:12),subtitle('Mimo ilgili fotoğrafları arıyor…')]))
      else if(aiError!=null)empty('Arama hazır değil',aiError!)
      else if(shown.isEmpty)empty('Fotoğraf bulunamadı','Farklı kelimeler dene veya filtreyi değiştir.')
      else photoGrid(shown,width),
    ]);
  }
  Widget photoGrid(List<Photo> items,double width){
    final columns=width>=1050?4:width>=730?3:width>=370?2:1;
    return GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:items.length,
      gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:columns,crossAxisSpacing:13,mainAxisSpacing:13,childAspectRatio:.80),
      itemBuilder:(ctx,i){
        final p=items[i];
        return Material(color:Colors.white,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>showPhoto(p),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Expanded(child:Stack(fit:StackFit.expand,children:[
            Center(child:PhotoImage(p)),
            Positioned(top:9,right:9,child:Material(color:Colors.white.withValues(alpha:.92),shape:const CircleBorder(),child:IconButton(tooltip:p.favorite?'Favoriden çıkar':'Favoriye ekle',icon:Icon(p.favorite?Icons.favorite:Icons.favorite_border,color:p.favorite?const Color(0xffad577f):_ink,size:19),onPressed:()=>toggle(p)))),
          ])),
          Padding(padding:const EdgeInsets.fromLTRB(12,9,12,10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(p.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,color:_ink)),
            const SizedBox(height:4),Text('${p.category} · ${dateLabel(p.date)}',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:_muted)),
          ])),
        ])));
      });
  }
  Widget collectionGrid(double width,{int? limit}){
    final available=categories.where((c)=>sorted.any((p)=>p.category==c)).toList();
    final shown=limit==null?available:available.take(limit).toList();
    final columns=width>=850?4:width>=570?3:2;
    return GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:shown.length,
      gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:columns,mainAxisSpacing:12,crossAxisSpacing:12,childAspectRatio:.92),
      itemBuilder:(ctx,i){final c=shown[i];final group=sorted.where((p)=>p.category==c).toList();
        return Material(color:Colors.white,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>openCollection(c),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Expanded(child:Center(child:PhotoImage(group.first))),
          Padding(padding:const EdgeInsets.all(12),child:Row(children:[Expanded(child:Text(c,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold))),Text('${group.length}',style:const TextStyle(color:_muted))])),
        ])));
      });
  }
  Widget collections(double width)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    title('Koleksiyonlar'),const SizedBox(height:8),subtitle('Fotoğraflar mevcut kategorilerine göre gruplandı; klasör fotoğraflarını Mimo otomatik sınıflandırır.'),const SizedBox(height:22),
    if(sorted.isEmpty)empty('Koleksiyon bulunamadı','Fotoğraf ekleyerek başlayabilirsin.')else collectionGrid(width),
  ]);
  Widget favorites(double width){
    final items=sorted.where((p)=>p.favorite).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      title('Favorilerin'),const SizedBox(height:6),subtitle('Saklamak istediğin en özel kareler.'),const SizedBox(height:22),
      if(items.isEmpty)empty('Henüz favorin yok','Fotoğrafların üzerindeki kalbe dokun.')else photoGrid(items,width),
    ]);
  }
  Widget empty(String heading,String detail)=>surface(Column(children:[mascot(130),title(heading,size:22),const SizedBox(height:6),subtitle(detail)]));
  Widget aiPanel(){
    final count=aiStatus?['indexed']??0;
    final done=aiStatus?['done']??0;
    final total=aiStatus?['total']??0;
    final failed=aiStatus?['failed']??0;
    final folder=aiStatus?['folder']??'';
    return surface(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:8,runSpacing:8,children:[
        title(phoneMode?'Telefon galerisi':'Yerel AI galerisi',size:20),
        FilledButton.tonalIcon(onPressed:ready&&!scanning&&!startingScan&&!phoneSyncing?startScan:null,icon:const Icon(Icons.auto_awesome),label:Text(phoneSyncing?'Eşitleniyor…':scanning||startingScan?'Analiz ediliyor…':phoneMode?'Galeriye izin ver / eşitle':'Klasörü tara')),
      ]),
      const SizedBox(height:6),
      subtitle(!ai.configured?'Backend başlatıldıktan sonra terminaldeki Flutter komutunu kullan.':!connected?'Backend ile bağlantı kurulamadı. Backend terminalini açık tut.':!ready?'Ollama veya gerekli modeller hazır değil.': 'Klasör: $folder · $count indekslenmiş fotoğraf'),
      if(scanning)...[const SizedBox(height:10),LinearProgressIndicator(value:total is int&&total>0&&done is int?(done/total).clamp(0.0,1.0).toDouble():null),const SizedBox(height:5),subtitle('$done / $total · $failed başarısız')],
      if(!scanning&&failed is int&&failed>0)subtitle('$failed fotoğraf analiz edilemedi. Son hata: ${aiStatus?['error']}. Yeniden tara ile tekrar dene.'),
      if(phoneMode&&phoneMessage.isNotEmpty)subtitle(phoneMessage),
      if(connected)Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()=>refresh(force:true),child:const Text('Yenile'))),
      subtitle(phoneMode?'İzin verilen fotoğrafların küçük önizlemeleri USB üzerinden yerel bilgisayarda analiz edilir. Orijinaller değişmez.':'Klasör, alt klasörleriyle birlikte taranır. Orijinal dosyalara dokunulmaz.'),
    ]));
  }
  Widget settings()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    title('Ayarlar'),const SizedBox(height:14),aiPanel(),const SizedBox(height:14),
    surface(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      title('AI ve gizlilik',size:23),const SizedBox(height:12),
      ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.memory,color:_purple),title:const Text('Görsel AI modeli'),subtitle:Text(ready?'Qwen + BGE-M3 · yerel':'Ollama bağlantısı bekleniyor')),
      const Divider(),const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.shield_outlined,color:_purple),title:Text('Yerel önizleme'),subtitle:Text('Klasör fotoğrafları ve AI açıklamaları yerel bilgisayarında işlenir. Elle seçilen önizlemeler oturumluk; AI indeksi ve indeksli fotoğraf favorileri kalıcıdır.')),
      const Divider(),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.image_outlined,color:_purple),title:const Text('Örnek fotoğraflar'),subtitle:const Text('Yapay olarak oluşturulmuş demo kareler'),trailing:TextButton(onPressed:(){setState(()=>photos=photos.where((p)=>!p.demo).toList());notice('Örnekler kaldırıldı.');},child:const Text('Kaldır'))),
    ])),
    const SizedBox(height:16),surface(Row(children:[mascot(95),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[title('Memora',size:23),subtitle('Mimo ile akıllı fotoğraf galerisi · 0.2 önizleme')]))])),
  ]);
}

class EditPhotoDialog extends StatefulWidget {
  final Photo photo;
  const EditPhotoDialog({super.key,required this.photo});
  @override State<EditPhotoDialog> createState()=>_EditPhotoDialogState();
}
class _EditPhotoDialogState extends State<EditPhotoDialog> {
  late final TextEditingController name,tags;
  late String category;
  @override void initState(){super.initState();name=TextEditingController(text:widget.photo.title);tags=TextEditingController(text:widget.photo.tags.join(', '));category=widget.photo.category;}
  @override void dispose(){name.dispose();tags.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Fotoğraf bilgileri'),
    content:SingleChildScrollView(child:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:name,decoration:const InputDecoration(labelText:'Başlık')),const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:category,decoration:const InputDecoration(labelText:'Kategori'),items:[for(final c in categories)DropdownMenuItem(value:c,child:Text(c))],onChanged:(v){if(v!=null)setState(()=>category=v);}),
      const SizedBox(height:12),TextField(controller:tags,maxLines:3,decoration:const InputDecoration(labelText:'Etiketler',hintText:'kedi, doğa, yaz…')),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('İptal')),FilledButton(onPressed:(){if(name.text.trim().isEmpty)return;Navigator.pop(context,widget.photo.copyWith(title:name.text.trim(),category:category,tags:tags.text.split(',').map((s)=>s.trim()).where((s)=>s.isNotEmpty).toSet().toList()));},child:const Text('Kaydet'))],
  );
}
