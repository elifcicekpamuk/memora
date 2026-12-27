# Memora – kurulum ve Android testi

Önce çalışan Flutter ve Python backend terminallerini durdur. Bu paket mevcut Flutter projesinin köküne açılır. LICENSE ve platform iskeleti korunur.

PowerShell:
    powershell -NoProfile -ExecutionPolicy Bypass -File .\setup_android.ps1
    flutter pub get
    .\.venv\Scripts\python.exe -m unittest discover -s backend -p "test_*.py" -v
    flutter analyze --no-fatal-infos
    flutter test

## Chrome ile önceki test
    .\.venv\Scripts\python.exe backend\server.py --folder "$HOME\Desktop\memora-test"

Başka terminalde backend'in yazdığı Flutter komutunu aynen çalıştır. Klasörü tara, ara ve bir fotoğrafı favoriye ekle. Flutter yeniden başlatıldığında favorinin kalmasını kontrol et.

## Android
1. Android Studio + SDK Platform, SDK Platform-Tools, SDK Command-line Tools kurulumu.
2. `flutter doctor --android-licenses` ve `flutter doctor -v`.
3. Telefonda Geliştirici seçenekleri > USB hata ayıklama; USB ile bağla ve telefonda izin ver.
4. `flutter devices` çıktısında telefonu gör.
5. Python backend'i durdurup telefon modu ile başlat:
    .\.venv\Scripts\python.exe backend\server.py --phone
6. Ayrı PowerShell'de:
    & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" reverse tcp:8765 tcp:8765
7. Backend terminalinde üretilen tokenli Flutter komutunu çalıştır, Android cihazını seç.
8. "Galeriye izin ver / eşitle" butonuna bas. Android 14+ üzerinde ilk test için birkaç fotoğrafa sınırlı erişim seçebilirsin.
9. İndeksleme tamamlandıktan sonra arama ve favorileri test et. Telefonun galerisine yeni fotoğraf ekle, uygulamaya geri dön ve bir dakika içinde eşitlenmesini doğrula.

Android sürümü şimdilik USB ile bilgisayardaki yerel AI'ı kullanır. Telefonun orijinalleri değiştirilmez; küçültülmüş kopyalar ve AI verileri PC'de kullanıcı ev dizinindeki .memora/phone içinde tutulur. Bu alan GitHub'a eklenmez. Gerçek cihaz derleme ve izin testleri henüz yapılmamıştır.
