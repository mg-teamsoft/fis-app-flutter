# MyFişApp — Quick Scan V1 frontend teslimatı

## 1. Mevcut mimarinin analizi

Uygulama Flutter, Provider/ChangeNotifier ve mevcut StatefulWidget/mixin yapısını kullanıyor. Alt bardaki Fotoğraf aksiyonu MainLayout üzerinden ImagePicker ile tek çekim yapıp `/receipt/process` yoluna gidiyordu. Ayrı `/receipt` sayfasındaki çoklu galeri seçimi, fotoğraf ekleme, sıralı görsel hazırlama ve STANDARD OCR/manuel sonuç kontrolü korunmuştur.

Kamera izni PermissionService; Android/iOS manifest ve Info.plist tanımları mevcut. `camera`, `image_picker`, `path_provider`, `image`, `flutter_image_compress`, `crypto`, `dio`, `provider`, `shared_preferences` ve `flutter_secure_storage` zaten bağımlılıktır. Önceden kalıcı upload kuyruğu ve bağlantı izleyicisi yoktu. SharedPreferences küçük tercihleri, secure storage token'ı, geçici dizin hazırlanmış görselleri saklıyordu.

Mevcut native kırpıcı Android'de OpenCV ve yerel ML Kit, iOS'ta Vision/Core Image ile worker thread üzerinde çalışır. Perspektif düzeltme ve OCR ile yön tahmini vardır. Mevcut dosya/init ve imzalı S3 PUT yeniden kullanıldı. STANDARD Job/sonuç ekranları kendi mevcut polling davranışlarını korur; QUICK için ekranlardan bağımsız merkezi bir worker eklendi.

Authentication ApiClient Bearer token'ı, kota/abonelik UserPlanProvider ve backend kontrolleri ile yönetilir. QUICK kota düşmez veya kota alanı göndermez. `/file/init` ve Job kabulündeki backend doğrulaması belirleyicidir. Offline çekim, backend kota kabulü anlamına gelmez.

## 2. Değişen dosyalar

Yeni dosyalar:

- `lib/model/quick_scan.dart`
- `lib/app/services/quick_scan_store.dart`
- `lib/app/services/quick_scan_api.dart`
- `lib/app/services/quick_scan_queue.dart`
- `lib/feature/page/quick_scan_page.dart`
- `lib/feature/widget/quick_scan_stats.dart`
- `test/quick_scan_page_test.dart`
- `lib/app/utils/receipt_search.dart`
- `test/quick_scan_queue_test.dart`
- `test/quick_scan_api_test.dart`
- `test/quick_scan_initialization_test.dart`
- `test/s3_presigned_headers_test.dart`
- `test/bottom_bar_layout_test.dart`
- `test/receipt_gallery_layout_test.dart`
- `test/receipt_search_test.dart`
- `test/receipt_missing_vat_test.dart`
- Bu teslimat dokümanı.

Güncellenen dosyalar:

- `lib/app/providers/general.dart`
- `lib/app/router/main_layout.dart`, `mixin_main_layout.dart`
- `lib/app/services/api_client.dart`, `auth_service.dart`, `user_service.dart`
- `lib/app/widget/bottombar.dart`
- `lib/app/services/s3_upload_service.dart`, `receipt_image_service.dart`
- `lib/feature/controller/receipt_gallery_controller.dart`
- `lib/feature/page/receipt_gallery_page.dart`
- `lib/feature/view/receipt_gallery_view.dart`
- `lib/feature/widget/receipt_gallery/recgal_export_controls.dart`
- `lib/feature/widget/receipt_gallery/recgal_list.dart`, `recgal_list_tile.dart`, `recgal_search_bar.dart`, `recgal_search_result.dart`
- `lib/feature/widget/receipt_jobs_dialog.dart`
- `lib/model/receipt_status.dart`
- `android/app/src/main/kotlin/com/example/fis_app_flutter/MainActivity.kt`, `ReceiptDocumentCropper.kt`, `ReceiptOrientation.kt`
- `ios/Runner/AppDelegate.swift`
- `test/receipt_image_service_test.dart`
- `test/receipt_status_export_test.dart`, `receipt_selection_scope_test.dart`

`docs/QUICK_SCAN_API_CONTRACT.md` geliştirme başında kullanıcı tarafından eklenmiş, Git tarafından izlenmeyen referans dosyaydı; içeriği değiştirilmedi. Backend kaynakları ve önceki sözleşmeler değiştirilmedi.

## 3. Modeller

`LocalScan`, `LocalScanStatus`, `QuickJob`, `ScanSessionCounts` eklendi. Receipt modeli yerine Job veya yerel kayıt kullanılmaz. Her fotoğrafta UUID v4 oluşturulur. `localQueueId`, aynı kalıcı `clientScanId` değeridir.

Kayıtta session/kullanıcı kimliği, orijinal/işlenmiş dosya yolu, localStatus, S3 key, uploadConfirmed, varsa existingJobId/backendJobId/Receipt bağlantısı, currentStage, deneme sayısı, nextRetryAt, hata kodu/mesajı, tarihler, canRetryDelivery ve temizleme bilgisi bulunur. Backend durumları ayrı QuickJob snapshot'ındadır. Snapshot yalnız durum alanlarını saklar; OCR payload'ı ve imzalı URL saklamaz.

## 4. Kalıcı kuyruk

Uygulama seviyesinde tek QuickScanQueue Provider bulunur. Ekran kapatmak worker'ı dispose etmez. Uygulama destek dizininde `quick_scans/<SHA256(userId)>/` altında her tarama için ayrı JSON journal ve özel görsel dosyaları tutulur. Bu klasör SharedPreferences'a büyük JSON/yüksek hacimli görsel yazılması yerine mevcut path_provider ve dart:io ile oluşturuldu; yeni veritabanı bağımlılığı eklenmedi.

Aynı kayıt için disk yazımları sıraya alınır. Journal `.pending` dosyasına flush edilir, aynı dizinde atomik rename ile checkpoint olur. İlk journal rename'inden önce kesilirse tamamlanmış pending journal açılışta kurtarılır. Mevcut checkpoint varsa yarım yeni yazım eski checkpoint'i bozmaz. Bozuk veya başka kullanıcıya ait journal sessizce silinmez: kuyruk açılmaz ve hata gösterilir.

Çekim kimliği ve journal dosya kopyasından önce kaydedilir. Fotoğraf özel dizine kopyalanıp flush/rename tamamlanır, journal yeniden kaydedilir; ancak bundan sonra başarılı çekim sayılır. Kopyalama sırasında kapanmada kalmış pending orijinal kurtarılır; eksik/bozuk dosya kontrol veya hata olarak ele alınır. Donanım/dosya sistemi düzeyinde fiziksel veri kaybına karşı mutlak garanti verilmez.

## 5. Yerel durum geçişleri

Normal yol:

`captured → preparingImage → readyToUpload → uploading → uploaded → submittingJob → submitted`

Geçici ağ/servis hatası `retryWaiting`, okunamayan görsel/hazırlama hatası `reviewRequired`, kalıcı hata veya deneme sınırı `failed` olur. Bunlar backend enum'u değildir. Retry mevcut checkpoint'e göre devam eder. Accepted backend Job'ların durumları journal içinde ayrı snapshot olarak güncellenir; backend REVIEW_REQUIRED yerel upload hatasına dönüştürülmez.

## 6. Görsel saklama ve temizleme

Orijinal `<id>.original`, hazırlanmış JPEG `<id>.jpg` olarak uygulamanın özel destek dizinindedir. Genel Fotoğraflar galerisine kayıt yapılmaz. Kamera cache kaynağı yalnız başarılı kalıcı kayıt sonrasında silinir. İşlenmiş dosya da pending/rename ile yazılır.

PUT onayı veya Job kabulü tek başına silme nedeni değildir. Yerel kopyalar ancak kabul edilmiş terminal Job + receiptId + güncel GET Receipt kimlik/COMPLETED doğrulaması sonrasında silinir. REVIEW_REQUIRED kayıtların orijinali korunur. Receipt oluşmayan inceleme ve hata kayıtları otomatik temizlenmez. S3 nesnesi silinmez.

Başarılı kayıtların büyük dosyaları temizlenir; küçük journal/oturum geçmişi korunur. Hatalı/inceleme kayıtları kullanıcı verisini korumak için süreye göre silinmez. Disk yazma hatası kullanıcıya depolama alanını kontrol etmesi gerektiğini bildirir; önceden boş byte kapasitesini ölçen yeni native servis eklenmedi.

## 7. Crop, yön ve resize

Mevcut native worker kuyrukları kullanılır. STANDARD ayarları korunur. QUICK'te küçük dikdörtgen adayları elenir (görsel alanının en az %30'u); aday etrafında %4 genişletme uygulanır. Native yerel OCR, önerilen kırpma dışında metin bulursa veya metin kanıtı yetersizse crop reddedilir, tam fotoğraf kullanılır. Sabit bir fiş dikdörtgeni uygulanmaz. Bu kontrol OCR'ın tespit edemediği metin için garanti değildir.

Perspektif/yön düzeltmesi mevcut native mekanizmadadır. Dikdörtgen bulunmayan tam fotoğraf fallback'inde ayrı OCR yön düzeltmesi yoktur; kompresör EXIF yönünü uygular. QUICK uzun kenarı en fazla 4096 px, JPEG kalite 88; STANDARD mevcut 2560 px davranışını korur. Upload mevcut servisin 7 MiB sınırını korur; sözleşmenin 10 MB üst sınırından daha sıkıdır.

Dart image decode/kenar kontrolü ve checksum hesapları compute isolate'ında, native crop ayrı native thread'de yürür. Çok küçük (kısa kenar <400 veya uzun kenar <700), bozuk ve çok az keskin kenarlı/neredeyse tek renk görseller kontrole bırakılır. Bu muhafazakâr kontrol tüm bulanık fotoğrafları veya OCR okunabilirliğini kanıtlamaz. Orijinal ve native çıktı kontrol edilir; gerçek fiş örnekleriyle eşik kalibrasyonu gerekir.

Görseli yakınlaştırarak inceleme ve yeniden çekme vardır. Yeni manuel crop editörü eklenmedi; güvenilir olmayan hazırlamada yeniden çekme yolu kullanılır. Çok uzun/düşük çözünürlüklü fişler otomatik kabul edilmek yerine kontrole düşebilir.

## 8. Kamera ve oturum

Alt bardaki mevcut Fotoğraf aksiyonu QuickScanPage'i açar; yeni alt menü yoktur. Arka kamera, yüksek çözünürlük, mikrofon kapalı. Çekim ve kalıcı kayıt sırasında yeniden çekim kilitlidir. Crop/upload/OCR beklenmeden sonraki çekim açılır. Başarılı kalıcı kayıt sonrası haptic feedback verilir; her fotoğrafta modal açılmaz.

Oturum UUID'si ekran açıldığında üretilir. Toplam/hazırlama/bekleyen/backend/Excel/kontrol/hata sayaçları LocalScan ve gerçek backend snapshot'ından hesaplanır. Sayaçlar başlığı üstte, sayısı altta ortalanmış küçük kartlarda gösterilir. Taramayı Bitir ve geri tuşu popup açmadan doğrudan Fişler'e döner. Kuyruk kayıtları korunur ve işlemler devam eder.

## 9. Kullanılan endpoint'ler

Tüm yollar mevcut ApiClient `/api` öneki ile çağrılır:

- `POST /api/file/init`: MIME, filename, SHA256, CRC32.
- İmzalı S3 URL'sine PUT: mevcut servis, Authorization header olmadan.
- `POST /api/upload/by-key`: yalnız key, mime, scanMode=QUICK, clientScanId, autoExport=true.
- `GET /api/job?page=...&limit=100`: sayfalı kullanıcı Job listesi.
- `GET /api/job/:jobId`: merkezi sorgu.
- `POST /api/job/:jobId/retry`: yalnız backend canRetry=true ise kullanıcı aksiyonu.
- `GET /api/receipts/:id`: güvenli temizleme doğrulaması ve mevcut detay.
- Önceden var olan `PATCH /api/receipts/:id`, `POST /api/receipts/export`: mevcut düzeltme ve manuel export.
- Mevcut `GET /api/users`: ilk doğrulanmış kullanıcı kapsamı için.

QUICK akışı `/excel/write`, `/template/write`, `/file/confirm` veya yeni bir endpoint çağırmaz. Otomatik Excel yalnız backend'e bırakılır.

## 10. Idempotency

Aynı fotoğrafın clientScanId'si değişmez. S3 key PUT'tan önce checkpoint edilir; uploadConfirmed başarılı PUT/duplicate asset cevabından sonra checkpoint olur. Job cevabı kaybolursa aynı key/ID/mod/autoExport ile yeniden POST edilir. Persist edilmiş upload tekrar yapılmaz. Liste yenilemede clientScanId üzerinden bulunan Job da yerel kayıtla uzlaştırılır.

`/file/init` duplicate + existingJobId döndürürse mevcut iş GET ile sorgulanır; ikinci Job oluşturulmaz. Mevcut STANDARD iş QUICK'e dönüştürülmez, otomatik aktarım varmış gibi gösterilmez. Mevcut key'siz duplicate cevabı veya yenilemede farklı key güvenli hata olur. S3 key ayrılmışken hazırlanmış dosya kaybolursa yeniden kodlama/yeni key üretme yerine görsel kontrolü gerekir.

## 11. Concurrency ve kapasite

QuickScanConfig varsayılanı tek pipeline worker, en fazla üç aktif deneme ve teslim bekleyen en fazla 100 yerel kayıttır. Workers 1–2 arasında sınırlandırılır; dolayısıyla eşzamanlı preparation ve upload da en fazla 2 olabilir. Native kırpıcılar zaten tek sıra kullandığından ve bitmap/Mat belleği yüksek olduğundan başlangıç 1 seçildi.

Tek ticking kilidi, kayıt busy set'i, refresh/worker koordinasyonu ve tek uygulama Provider'ı vardır. Ekran açılması yeni worker oluşturmaz. Kamera çekimleri diğer dosyaların işlenmesini beklemez. Backend worker concurrency'si istemcide yeniden uygulanmaz.

## 12. Retry ve hata yönetimi

Geçici timeout/connection/408/429/5xx hataları exponential backoff + 0–1000 ms jitter ile en fazla üç aktif deneme alır. Retry-After saniye/HTTP tarihi dikkate alınır. İlk başarısız denemeden sonra taban 4 saniyedir. İnternet/API host'una TCP erişimi yoksa aktif deneme harcanmaz; yeniden erişim periyodik kontrol edilir. Transfer sırasında bağlantı kaybı doğrulanırsa ilgili deneme geri alınır.

S3'ün açık RequestExpired/ExpiredToken/expired request 403 yanıtı yetkili `/file/init` yolundan yeniden URL alma denemesine döner. Genel S3 AccessDenied ve API 401/403 otomatik retry değildir. Kota, veri/KDV ve belirsiz export kodları otomatik retry almaz. Üç deneme sonrası geçici teslim hatasına kullanıcı aynı ID ile yeniden teslim aksiyonu uygulayabilir. Kota/hesap engelinde kullanıcı engeli giderdiğini açıkça belirterek tekrar deneyebilir; kalıcı veri veya ID çakışmasında kör tekrar yoktur.

Backend analiz retry'si frontend'den otomatik başlatılmaz. Manuel Job retry canRetry ile sınırlıdır. Excel hatası yeniden OCR/upload başlatmaz; mevcut güvenli Receipt export akışı kullanılır. UNKNOWN/OUTCOME_UNKNOWN için yeni otomatik export eklenmedi.

## 13. Lifecycle ve crash recovery

MainLayout açılırken mevcut oturuma bağlanır ve kullanıcı journal'ları yüklenir. Token'a hash ile bağlanmış, daha önce sunucudan doğrulanmış kullanıcı kimliği mevcut token saklama mekanizmasında tutulur; aynı geçerli oturum offline açıldığında kapsam korunur. İlk kez doğrulanmamış bir oturum offline kuyruk açamaz.

Tamamlanan preparation/upload aşamaları tekrar yapılmaz; hazırlama yarıda kaldıysa yeniden hazırlanır. jobId varsa backend sorgulanır; kabul cevabı belirsizse aynı kimlikle devam edilir. Üç deneme sınırındaki yarım teslim otomatik dördüncü denemeye geçmez.

Arka planda yeni aşama/polling başlatılmaz; mevcut I/O sonuçları güvenli checkpoint olabilir. Resume güncel sorgulamayı açar. Uygulama kapalıyken frontend worker çalışma garantisi yoktur. Backend'e kabul edilmiş işler frontend'den bağımsızdır. Yeni native background service kurulmadı.

## 14. Merkezi Job takibi

QUICK Job'lar için tek scheduler kullanılır. Az sayıdaki aktif işte yaklaşık 2.5–3 saniye hedeflenir. Büyük grupta en fazla 12 Job sorgulu, döngüsel ve istek bütçesine göre daha yavaş round uygulanır (en az sorgu başına yaklaşık 1.2 saniye). 429'da Retry-After/backoff uygulanır. DONE/DEAD Job'lar yeniden poll edilmez; gerektiğinde yalnız Receipt temizleme doğrulaması yapılır. Başka cihazda oluşturulup liste ile bulunan aktif işler de merkezi takibe girer.

Etiketler yalnız sözleşmedeki currentStage/queueState ve receiptStatus'tan üretilir. İşleme tamamlanması export tamamlanması sayılmaz. Retry'deki export işi backend'in sorumluluğundadır. Boş kuyrukta gereksiz sürekli timer çalışmaz.

## 15. Fişler entegrasyonu ve güncel ekran düzeni

**Fişler** başlığı ortadadır. Ay gruplarının açılır/kapanır başlıkları açık mavi arka planla ayrılır; fiş içerikleri ayrı yüzeydedir. Üst bölüm küçük ekranlarda kaydırılabilir.

Beş durum filtresi, kendi adetleriyle gösterilir: **Tümü (10)**, **Aktarılabilir (6)**, **Kontrol gerekli (1)**, **Hatalı (3)** ve **Aktarılan (4)**. Bu sayılar yalnız biçim örneğidir; gerçek değerler mevcut kullanıcı/müşteri için yüklenmiş fişlerden hesaplanır. Sayaçlar seçili durum filtresinden bağımsızdır; gruplar çakışabileceği için toplamları Tümü sayısına eşit olmak zorunda değildir. Hatalı filtresi işleme FAILED ve aktarım FAILED/UNKNOWN/OUTCOME_UNKNOWN durumlarını kapsar. Fiş bazındaki durum etiketleri birbirinden ayrı tutulur.

**Tarama durumları** düğmesi yerel kuyruk ve backend Job görünümünü açar. Yerel kayıt, backend Job ve normal Receipt modelleri ayrıdır. localQueueId/clientScanId/jobId bağlantılarıyla mükerrer işlem satırları bastırılır. receiptId oluştuğunda durum ana Fişler listesinde gösterilir; liste yeniden sorgulanır.

Seçim kapalıyken düğme **Seçim Yap**, açıkken kırmızı **Seçimden çık** metnini gösterir. Seçim kutucuğu her fiş kartının içinde, bilgilerin solunda ve aynı satırdadır. Seçilemeyen fişin açıklaması kartın altında gösterilir. Bu etiketler `receipt_gallery_layout_test.dart`, `receipt_selection_scope_test.dart`, `receipt_status_export_test.dart` ve `receipt_search_test.dart` içindeki widget testlerinde de kullanılır.

Seçim panelinde **Tüm aktarılabilirleri seç** ve **Seçimleri kaldır** üsttedir; genişlik yeterliyse yan yana, yetmezse alt alta yerleşir. Alt satırın solunda seçili adet ve toplam tutar, sağ kenarında **Excel'e aktar** düğmesi bulunur. En fazla 100 fiş seçilebilir. Arama veya filtre değişimi seçimleri temizler; toplu seçim yalnız mevcut sonuç kapsamını içerir.

Backend ve yerel durum değişimleri fiş listesini günceller. Otomatik export işi terminal olana kadar ilgili Receipt manuel seçimden çıkarılır; gönderimden önce Job durumu yenilenir. Backend canExport ve atomik rezervasyon son otoritedir; frontend kontrolü rezervasyon garantisi değildir. Hata sonuçları, fiş düzeltme, KDV editörü ve workbook indirme korunmuştur.

## 16. KDV ve kullanıcı düzeltmesi

Tek/çoklu KDV modeline veya oran sayısına kısıt eklenmedi. Backend otomatik uygunluğu belirler. Veri/KDV hataları mevcut Receipt detail/edit ve açık OCR review onayına gider. acknowledgeReview hiçbir QUICK isteğinde otomatik gönderilmez.

Receipt üretilemeyen bir Job için finansal kayıt uydurulmaz. Sözleşmede böyle bir Job'ın payload'ını PATCH eden endpoint yoktur; varsa canRetry ile backend retry, orijinali inceleme ve yeniden çekme kullanılır. Receipt varsa mevcut PATCH/export kullanılır.

## 17. Güvenlik ve kullanıcı izolasyonu

Kuyruk kullanıcı dizinine izoledir; local dosya yolları da bu dizinle doğrulanır. Token değişimi/temizlenmesi kuyruk gateway'ini iptal eder, görünür kayıtları hemen temizler. Logout revocation yanıtını beklemeden worker'ı durdurur. Kalıcı fotoğraflar diğer kullanıcıyla yüklenmez. Eski kapsamda tamamlanan güvenli dosya checkpoint'i eski kullanıcı dizininde kalır.

QUICK API isteklerinde requiredSessionToken yerel guard'ı vardır; Bearer token değişmişse istek gönderilmez. Token JSON journal'a yazılmaz. Kamera çekimi sırasında kullanıcı değişirse eski fotoğraf yeni hesaba alınmaz.

ApiClient loglarından header/body ve query çıkarıldı; S3 hata loglarından imzalı URL/header/body çıkarıldı. QuickScan logları yalnız tarama/Job kimliği, aşama, deneme, süre ve hata kodu içerir. Yeni monitoring platformu yoktur.

## 18. Konfigürasyon ve bağımlılıklar

Yeni paket yoktur. QuickScanConfig: automatic=true, workers=1 (üst sınır 2), maxAttempts=3, capacity=100, pollInterval=2500 ms. Native taraf QUICK bayrağı mevcut method channel üzerinden iletilir; STANDARD çağrısında bayrak yoktur. QuickScanStore ve gateway enjekte edilebilir; testlerde gerçek geçici dosyalar ve sahte ağ kullanılır.

## 19. Otomatik doğrulama

Son tam paket doğrulaması (KDV düzenleme, bilgi fişi eleme ve seçim yönlendirmesi dahil):

- `flutter analyze --no-pub`: **No issues found**.
- `flutter test --no-pub --reporter expanded`: **238 test başarılı** (mevcut regresyonlar dahil).
- `git diff --check`: temiz.
- `xcrun swiftc -frontend -parse ios/Runner/AppDelegate.swift`: başarılı; yalnız Swift sözdizimi kontrolüdür, native build değildir.

Android/iOS tam build, gerçek kamera/native OCR, canlı backend/S3 ve gerçek otomatik Excel testi çalıştırılmadı. Testler backend/S3/native kamera yerine mock gateway/transport/native channel kullanır. Restart testleri nesne yeniden oluşturma ve gerçek disk journal'larından yüklemeyi kapsar; fiziksel cihaz process kill veya canlı backend E2E testi olarak yorumlanmamalıdır.

Kapsam: 1/10/30 çekim, pending upload sırasında yeni çekim, çift çekim koruması, disk doluluğu hatası, missing file, offline/restart, prepare/upload/submit checkpoint recovery, kaybolan kabul yanıtı, üç deneme sınırı, süreli upload yenileme, sabit key/UUID, duplicate existingJob, clientScanId uzlaştırması, concurrency üst sınırı, lifecycle, logout/kullanıcı kapsamı, terminal polling/Receipt temizleme, gerçek durum sayaçları, export seçimi, düşük kaliteli görsel reddi ve tam uzun görsel fallback'inin kalıcı hedefe yazılması.

## 20. Gerçek cihaz ve staging testleri

Android ve iOS'ta kamera/izin reddi, hızlı çift tıklama, 10/30 gerçek fiş, telefon ısınması/bellek, arama/arka plan/resume, uygulamayı zorla kapatma, uçak modu, Wi-Fi/hücresel geçiş, disk doluluğu, logout sırasında PUT/Job kabulü test edilmelidir.

Normal/eğik/180 derece/düşük ışık/açık-koyu arka plan/çok uzun/çoklu KDV tablolu ve bulanık gerçek fişlerde crop dışı metin koruması ve okunabilirlik incelenmelidir. Yerel OCR eşiklerinin tüm metni gördüğü varsayılmamalıdır. Canlı S3 presign expiry, network cut, aynı clientScanId replay, backend kota/kapasite, duplicate, REVIEW_REQUIRED, terminal hata, otomatik Excel, workbook busy ve OUTCOME_UNKNOWN staging'de doğrulanmalıdır.

## 21. Backend sözleşmesi farkları ve eksikler

- Yerel eski Receipt sözleşmesi hızlı taramayı kapsam dışı sayıyor; QUICK sözleşmesi bu konuda yeni referanstır. Eski belgede UNKNOWN manuel export yasak; önceki frontend geliştirmesinde açık kullanıcı talebiyle dar manuel istisna var. QUICK bunu otomatik seçmez ve eski davranışı değiştirmez. Belgelerin backend tarafından senkronize edilmesi gerekir.
- Eski frontend S3 init parser'ı yalnız presignedUrl kabul ediyordu. QUICK raw init/duplicate key/existingJobId yolunu kullanır. Ortak S3 limitinin 7 MiB olması 10 MB backend sınırından daha sıkıdır.
- Süresi dolan PUT için sözleşmede ayrı key'e bağlı URL yenileme/HEAD doğrulama endpoint'i yoktur. Mevcut init yeniden kullanılır; farklı key gelirse değiştirilmez ve kontrol istenir. Pending asset'in duplicate cevabının gerçekten yüklenmiş S3 nesnesi anlamına geldiği staging'de doğrulanmalıdır.
- duplicate existingJobId STANDARD işi gösteriyorsa mevcut iş korunur; mod yükseltme endpoint'i olmadığı için otomatik QUICK/Excel varmış gibi davranılmaz.
- Receipt üretilemeyen REVIEW_REQUIRED Job'ı düzenleme ve belirsiz workbook kilidini açma public endpoint'i yoktur; yeni endpoint uydurulmadı.

## 22. Açık teknik riskler

Kamera ve native değişikliklerin Android/iOS tam build/cihaz doğrulaması yapılmadan release edilmemesi gerekir. Basit netlik kontrolü OCR kalite garantisi değildir; crop dışı OCR da tespit edilmeyen veriyi koruduğunu kanıtlayamaz. Çok uzun fişlerin 4096 px'e küçülmesi metin çözünürlüğünü etkileyebilir; orijinal saklanır ve kontrole düşebilir.

TCP reachability kontrolü bağlantı event stream'i değildir; ağ geri geldiğinde otomatik devam en geç sonraki kontrolle olur. Offline denemeler tüketilmez; erişilebilir host arkasındaki servis arızaları gerçek deneme sayılır. Aynı uygulamadaki diğer ekranların istekleri de backend'in ortak IP limitini tüketebilir.

Metadata geçmişi ve kullanıcı kontrolündeki hata görselleri saklanır; uzun kullanımda depolama yönetimi gerekebilir. Bozuk journal otomatik silinmediğinden manuel inceleme gerekebilir. Dosya sistemi ile kamera kaynağı arasında fiziksel transaction yoktur; başarı bildirimi yalnız kalıcı kayıt sonrası yapılır.

## 23. Release kontrolleri

Staging sözleşme/kimlik doğrulama, required index/backend worker rollout, gerçek cihaz native build, kamera/lifecycle/network/disk senaryoları, crop/KDV metni koruması ve 1/10/30 E2E tamamlanmalıdır. EXPORTED/EXPORTING/UNKNOWN/OUTCOME_UNKNOWN tekrar yazılmamalı; tek/çoklu KDV, çoklu fotoğraf, hesap, manuel düzeltme, toplu export ve dosya indirme regresyonu doğrulanmalıdır. Yeni özellik adına production deployment, migration, Git commit veya push yapılmadı.


## 2 Aralık 2026 — Kuyruk açılışı düzeltmesi

Önceki genel açılış mesajı hata kaynağını saklıyordu. Artık SESSION_REQUIRED, SESSION_STORAGE, USER_PROFILE (varsa HTTP kodu), LOCAL_STORAGE ve QUEUE_DATA_INVALID mesajları ayrıdır. Hassas içerik olmadan `quick_scan.init_failed stage=... type=... http=...` loglanır. Kamera ekranından kuyruğu yeniden açma aksiyonu vardır; hazır olmayan kuyrukta çekim güvenlik gereği kapalı kalır.

Journal'lar artık görsel dosya adlarını göreli saklar. Eski mutlak yollar, taşınmış uygulama konteynerindeki aynı kullanıcı kapsamı ve aynı tarama dosya adı doğrulanarak mevcut dizine çözülür; başka kullanıcıya ait yol kabul edilmez, eski dizinden dosya okunmaz. Bozuk alan türleri kontrollü kuyruk veri hatasına dönüşür; görseller silinmez. Bozulmuş türetilmiş kullanıcı önbelleği doğrulanmış kullanıcı API'sinden yeniden alınabilir.

Mevcut UserService parser'ının yalnız userId içeren kullanıcı yanıtını kabul etmemesi düzeltildi. Kullanıcı API hataları artık yanıt gövdesini taşımadan HTTP kodunu korur. Bu değişiklikler cihazdaki özgül arızanın hangi aşamada gerçekleştiğini tek başına kanıtlamaz; yeni hata kodu/loguyla doğrulanmalıdır.

Tarama bitiş popup'ı son ekran düzenlemesinde kaldırıldı; sayaçlar cihazdaki fotoğraf kaydı ile backend'deki Receipt durumunu ayrı gösterir. Alt bar yüksekliği de gerçek metin ölçüsüne göre genişler; iki ekran genişliği ve üç metin ölçeğinde taşma testi vardır.

Son doğrulama: tam Flutter test paketi **163 test başarılı**, Dart analizi temiz, `git diff --check` temiz. Ek açılış testleri taşınmış konteynerde eski journal kurtarma, göreli yol round-trip, yabancı kapsam reddi, hata aşaması mesajları ve userId-only profil yanıtını kapsar. Gerçek cihazdaki açılış ve canlı backend teslimi henüz doğrulanmadı.

## 4 Aralık 2026 — Init sonrası S3 teslimi ve görünürlük

Kullanıcının yalnız `/api/file/init → 200` görmesi, S3 PUT veya Job kabulü kanıtı değildir. Asset kaydı init sırasında oluşabilir. Kamera ekranındaki Çekilen sayacı yalnız kalıcı yerel çekimi sayar. Taramayı Bitir upload'u tetiklemez; worker çekimden sonra başlar.

QUICK upload artık init yanıtında Content-Type header'ı eksikse bilinen hazırlanmış JPEG MIME'ını gönderir. Backend'in verdiği imzalı header'lar korunur; Content-Type büyük/küçük harf farkıyla tekrar eklenmez. S3 istemcisi API Bearer header'larından ayrı tutulur. Ortak S3 servisine gönderim timeout'u eklendi; varsayılan mevcut receive timeout konfigürasyonuyla aynı, 20 saniyedir.

Checkpoint olayları artık Flutter konsolunda da görünür. Init cevabı için yalnız key/URL alanlarının mevcut olup olmadığı ve duplicate bayrağı; PUT başlangıç/bitiş/hata için scan kimliği, HTTP durumu, transport hata tipi ve varsa XML S3 hata kodu yazılır. İmzalı URL, token, header değerleri, görsel veya yanıt gövdesi loglanmaz. Kamera ekranı son fotoğrafın gerçek yerel/backend etiketini ve güvenli hata mesajını gösterir. S3 403, API oturumu/kota hatası olarak sınıflandırılmaz.

Yeni mock transport testleri normal init → PUT → Job sıralamasını, 200/204 PUT başarılarını, eksik Content-Type tamamlamasını, imzalı header korumasını, S3'e Authorization taşınmamasını ve 403'ün upload aşaması olarak işaretlenmesini kapsar. Bunlar canlı S3 başarısı olarak yorumlanmamalıdır. Kullanıcı cihazındaki kesin durma noktası yeni `quick_scan.*` loglarıyla doğrulanmalıdır.

Son doğrulama: tam Flutter test paketi **167 test başarılı**, Dart analizi ve `git diff --check` temiz. Canlı S3/backend testi yapılmadı.

## 4 Aralık 2026 — AccessDenied / hoisted checksum düzeltmesi

Yerel backend repository'sindeki `src/routes/files.ts` ve `src/services/s3Service.ts` salt okunur incelendi. `/file/init`, PutObjectCommand içine ChecksumCRC32 koyuyor ve aynı checksum'u response headers içinde de dönüyor. Backend'in kurulu AWS SDK'sıyla dummy credentials kullanılarak, AWS'ye istek yapmadan üretilen örnekte `X-Amz-SignedHeaders=host`, checksum ise `x-amz-checksum-crc32` query parametresinde gözlendi. Backend veya AWS ayarı değiştirilmedi; gerçek credential/URL loglanmadı.

Frontend artık imzalı URL query'sine taşınmış, SignedHeaders içinde olmayan ve query değeriyle aynı olan `x-amz-*` başlığını PUT header'ında ikinci kez göndermiyor. URL aynen korunur; checksum kontrolü devre dışı bırakılmaz. SignedHeaders içinde açıkça imzalanmış başlıklar korunur. Header/query değeri çelişirse upload güvenli biçimde durur. Bu, AWS'nin HeadersNotSigned olarak AccessDenied döndürebildiği bir uyumsuzluğu giderir; kullanıcının canlı reddinin kesin nedeni ancak yeni canlı sonuçla doğrulanabilir. Başka IAM/bucket policy AccessDenied nedenleri bu yerel kontrolle dışlanmış değildir.

S3 hata loguna hassas metin yerine sınırlı `reason` sınıflandırması eklendi (UNSIGNED_HEADERS / PUTOBJECT_PERMISSION / EXPLICIT_DENY / UNSPECIFIED). Raw Message, bucket/ARN, credential, imzalı URL veya headers değerleri yazılmaz.

Yeni testler query'ye taşınmış CRC32 başlığının kaldırılmasını, query/checksum korunmasını, gerçekten imzalı checksum başlığının tutulmasını, büyük/küçük harf uyumunu, tutarsız değerlerde güvenli reddi ve QuickScanApi üzerinden tam PUT isteğinin backend presigner formatıyla uyumunu kapsar. Bunlar mock HTTP testleridir; canlı S3 upload testi değildir.

Son doğrulama: tam Flutter paketi **172 test başarılı**; analiz ve diff kontrolü temiz. Canlı S3 sonucu kullanıcı cihazında doğrulanmalıdır.


## 4 Aralık 2026 — Job liste yanıtı düzeltmesi

Yerel backend `src/routes/jobs.ts` GET `/job` cevabı `{status, page, limit, total, items}` biçimindedir. Frontend yanlışlıkla yalnız `jobs` alanını okuduğu için HTTP 200 ve boş liste dahil geçerli cevaplarda INVALID_JOB_LIST oluşuyordu. QuickScanApi artık `items` alanını esas alır; önceki `jobs` zarfını da okuyabilir. Eksik/bozuk liste ve kimliksiz öğeler sessizce boş listeye çevrilmez. Liste yenileme hataları hassas gövde olmadan HTTP/kategori bilgisiyle loglanır.

Ek dokuz regresyon testi gerçek items zarfında boş/dolu liste, eski jobs zarfı, bozuk cevaplar ve QuickScanQueue üzerinden boş başarılı listede eski uyarının kalkması/yerel fotoğrafın korunmasını kapsar. Tam Flutter paketi **181 test başarılı**; analiz ve diff kontrolü temiz. Backend kodunda değişiklik yapılmadı.


## Fiş arama düzeltmesi

Yerel arama `lib/app/utils/receipt_search.dart` üzerinden ortak kurallarla yapılır. Türkçe I/İ/ı ve aksanlı harfler eşleştirilir, boşluklar normalize edilir. Firma ve fiş numarasında parçalı metin eşleşmesi vardır; önceki dağınık harf/subsequence yöntemi kaldırıldı. Tutarın nokta/virgül ve binlik ayraçlı biçimleri, lira simgesi ve yaygın sayısal/ISO/ay isimli tarih biçimleri desteklenir. Birden fazla sözcük farklı alanlarla birlikte eşleşebilir.

Tarih aralığı gün bazında ve sınırlar dahil uygulanır; tarihsiz kayıtlar tarih aralığında gösterilmez. Seçili durum filtresi arama ile birlikte uygulanır. Arama yerel olduğu için yapay 600 ms bekleme kaldırıldı. Sonuçlar eski liste üstüne bulanık katman olarak değil, tek sonuç listesi olarak çizilir; eşleşmeyen fişler arka planda kalmaz. Aramayı temizle butonu kontrastı/tooltip'i düzeltildi. Sorgu değişince seçim temizlenir; tümünü seç yalnız görünür sonuç kapsamındadır.

22 yeni arama testi Türkçe/Latin harfler, fiş numarası, tarih/tutar biçimleri, boşluklar, yanlış harf eşleşmelerinin reddi, inclusive tarih aralığı, tek sonuç listesi, durum + sorgu, tarih + sorgu, arama temizleme, seçim kapsamı ve sayfa kapanışını kapsar. Tam test paketi **206 test başarılı**, analiz ve diff temiz. Backend endpoint'i veya veri modeli alanı eklenmedi.

## Metin ve dokümantasyon tutarlılığı kontrolü

Aktif seçim düğmesinin kapalı durum etiketi **Seçim Yap**, açık durum etiketi **Seçimden çık** olarak standarttır. Dart kaynakları ve testlerde yapılan kapsamlı taramada bu etiketlerin kullanıldığı doğrulandı. Eski dokümanda kalan farklı düğme adı ve geçersiz ekran düzeni açıklamaları kaldırılarak 15. bölüm güncel yerleşimle birleştirildi. Değişen dosyalar listesi son eklenen arama, açılış, S3 ve yerleşim testlerini de kapsar.

Bu tutarlılık kontrolünde `receipt_gallery_layout_test.dart`, `receipt_selection_scope_test.dart`, `receipt_status_export_test.dart` ve `receipt_search_test.dart` yeniden çalıştırıldı: **42 ilgili test başarılı**. Dart analizi ve `git diff --check` temiz. Bu aşamadaki son tam paket sonucu 206 idi; güncel sonuç 19. bölümde yer alır.


## Hızlı tarama bitişi ve sayaç kartları

Taramayı Bitir popup göstermeden Fişler sayfasına döner; devam eden yükleme ve işleme kuyruğu korunur. Tarama durumları penceresindeki Yeniden çek akışından dönüldüğünde alttaki pencere de kapanır ve Fişler görünür.

Sayaçlar başlık üstte ve sayı altta ortalanmış, belirgin çerçeveli kartlarda gösterilir. Çekilen, Hazırlanıyor, Yükleme bekliyor, İşleniyor ve Excel'e Aktarıldı üst sıradadır. Hata ve Kontrol Gerekli yalnız kendi sayıları sıfırdan büyük olduğunda ikinci sırada yan yana görünür. Küçük ekranlarda bilgi/kart bölümü kaydırılır; çekim butonu görünür kalır. Dokuz yeni widget testi kart değerlerini, dar/geniş ekranları, büyük metni, popup olmadan dönüşü ve kuyruk yaşam süresini doğrular. Tam paket: **215 test başarılı**; Dart analizi ve diff kontrolü temiz. Gerçek cihaz kamerası ve canlı backend bu kontrolde kullanılmadı.


5 Aralık 2026 düzenlemesi: Kartlar ve Fişi çek butonu ekranın altına hizalanır; kamera kalan alanı doldurur. Bilgi bölümünün yüksekliği içerikle sınırlanarak kamera önizlemesine daha fazla alan ayrılır; küçük ekranlarda bilgi bölümü kaydırılabilir. Beş üst kart ve koşullu alt kartların satır konumları, yeni başlıklar ve sıfır sayaçların gizlenmesi dahil 9 hızlı tarama widget testi başarılı. Dart analizi ve diff kontrolü temiz.


## 16 Aralık 2026 — Eksik KDV oranını düzenleme

STANDARD taramada `vatRows: []`, `transactionType.kdvRate: null` ve `vat_evidence_incomplete` dönen bir fişte KDV oranı seçimi görünmüyordu. Ortak KDV editörü artık detaylar boşken de oranı seçilmemiş bir satır ve alan uyarısı gösterir; yanıtın mevcut toplam KDV tutarı korunur. Son satır silindiğinde de boş oran seçimi görünür kalır. Boş satırdaki oranı kullanıcı seçer. KDV satırı ekleme butonu kaldırıldı; mevcut satırlar düzenlenebilir.

Vision KDV uyarıları editörde gösterilir. Null oran düzenleme sırasında sıfıra çevrilmez; eksik, geçersiz veya %0 oranla pozitif KDV içeren satırlar kaydı/aktarımı engeller. Gerçek %0 ve sıfır tutar geçerlidir. Tek oran düzeltmesi, detay satırıyla birlikte eski `KDV (%)` alanını da günceller; Excel isteğinde üst seviye ve işlem türü oranları tutarlı kalır.

Altı yeni regresyon testi, uyarı kodu olan/olmayan eksik oranı, null detay oranını, son satırın silinmesini, sıfır oran doğrulamasını, KDV düzenleme penceresindeki PATCH isteğini ve REVIEW_REQUIRED taramadan Excel isteğine kadar düzeltme akışını kapsar. 4.860,00 TL toplam ve 48,12 TL KDV örneğinde kullanıcı %1 seçtiğinde gönderilen oran ve tutar doğrulandı. Tam paket: **222 test başarılı**; analiz ve diff kontrolü temiz.


## 16 Aralık 2026 — Bilgi fişlerinin terminal olarak elenmesi

Belge sınıflandırmasının kaynağı backend’in açık `discarded: true` alanıdır. Görsel/metin veya yalnız `documentType` üzerinden tahmin yapılmaz. Ortak `DocumentDisposition` modeli kök, `job` ve `response` zarflarını okur. `done` / `DONE`, başarı, inceleme veya tekrar deneme alanlarıyla çelişse de eleme kararı önce uygulanır. Yeni alanları içermeyen eski yanıtların davranışı korunur.

- Standart tarama sonuçlarında elenen belgenin görseli, nötr **Elendi** bilgisinin üstünde yakınlaştırılabilir olarak gösterilir; düzenleyici, seçim, onay diyaloğu veya yeniden deneme açılmaz. Diğer fişlerin düzenleme ve aktarımı devam eder. Başlatma yanıtında doğrudan elenen belge sonuç düzenleyicisine gönderilmez.
- Mesaj için boş olmayan `discardMessage` kullanılır. Eksik/boşsa: **Bilgi fişi elendi. Dijital e-Fatura/e-Arşiv belgesini kullanın.**
- Hızlı tarama kaydı `discarded` yerel durumuyla journal’a yazılır; neden, belge türü ve mesaj da saklanır. Polling/otomatik retry ve manuel retry durur; kota engeli, hata veya kontrol gerektiren fiş olarak sayılmaz. Uygulama kuyruğu yeniden oluşturulup diskten açıldığında eksik yerel görsel yeniden yükleme başlatmaz. Eski liste yanıtı terminal eleme kararını geri alamaz.
- Elenen kaydın uygulamaya ait geçici görselleri mevcut sınırlı temizleme döngüsünde temizlenir; journal korunur. Galerideki kaynak fotoğrafa dokunulmaz. Receipt doğrulama isteği gerekmez. Diğer belgeler bağımsız işlenir.
- `GET /api/job/:jobId` içindeki `job`, `GET /api/job/:jobId/receipt` kök alanları, `GET /api/job` içindeki `items` ve `POST /api/image/upload` içindeki `response` desteklenir. Senkron çoklu yüklemede `responses` öğeleri ayrı sınıflandırılır; bir bilgi fişi diğerlerinin sonucunu değiştirmez.
- Elenen veri Receipt oluşturma/güncelleme ve Excel yazma servislerinde de engellenir. Frontend bu akışta kota azaltma isteği göndermez; backend’in kota muhasebesi bu değişikliğin kapsamı dışındadır.

13 yeni regresyon testi yanıt zarflarını, çelişkili durumları, varsayılan mesajı, eski yanıtları, karışık senkron sonuçları, API yollarını, yazma isteklerinin engellenmesini, polling’in durmasını, gerçek disk journal’ından yeniden açılmayı, kaynak fotoğrafın korunmasını, liste uzlaştırmasını ve karışık sonuç ekranında yalnız geçerli fişin Excel’e aktarılmasını kapsar. Tam paket **235 test başarılı**; `flutter analyze --no-pub` ve `git diff --check` temiz. Canlı backend veya fiziksel cihaz testi yapılmadı.


Aktarım sonrası yönlendirme: seçili geçerli fişler Excel’e yazıldıktan sonra sonuç ekranında yalnız elenen bilgi fişleri kalmışsa işlem tamamlanmış sayılır ve mevcut 3 saniyelik bildirim süresinin ardından ana sayfaya dönülür. Bilgi fişleri Excel’e yazılmaz; başarısız veya henüz işlenmemiş normal fişler bu tamamlanma koşulunu sağlamaz. Karışık sonuç ekranı testi ana sayfaya dönüşü ve yalnız tek geçerli fiş için yazma isteği gönderildiğini doğrular.


## 16 Aralık 2026 — Seçilemeyen fişlerde düzeltme yönlendirmesi

Seçim modunda seçilemeyen fişlerin kartında neden açıklaması gösterilir. Düzenlenebilir doğrulama/inceleme hatalarında **Düzelt** bağlantısı bulunur; backend hata kodu mevcutsa KDV veya tarih gibi bilinen sorun Türkçe açıklanır. Pasif seçim kutusuna, açıklamaya veya Düzelt bağlantısına dokunmak mevcut fiş düzenleme penceresini açar. Kaydetme sonrası liste backend’den yenilenir; seçim modu açık kalır. Fişin seçilebilirliği yalnız güncel backend yanıtıyla açılır. Tüm aktarılabilirleri seç işlemi, düzeltme öncesinde bu fişleri kapsam dışı tutar.

Aktarılmış, aktarımı süren veya sonucu belirsiz fişlerde düzenleme yoluyla aktarım engelinin kalkacağı söylenmez; durum açıklaması ve **Detayları gör** bağlantısı gösterilir. Salt okunur müşteri kapsamına düzenleme eklenmez.

Üç yeni widget testi Düzelt bağlantısı, pasif kutu ve açıklama üzerinden aynı düzenleme akışını; kaydetme/PATCH, seçim modunun korunması, güncel uygunluk ve tümünü seç kapsamını doğrular. Dar ekran da kapsanır.


## 16 Aralık 2026 — Hızlı taramada sabit tek satır sayaçlar

Kamera alanının durum değişikliklerinde küçülmemesi için sayaçlar sabit beş kart halinde tek satıra alındı: **Çekilen**, **İşleniyor**, **Excel’e Aktarıldı**, **Hata**, **Kontrol Gerekli**. Hata/Kontrol Gerekli sıfır olduğunda da görünür; ikinci satır eklenmez. Hazırlanıyor ve Yükleme bekliyor kartları kaldırıldı, bu aşamalar İşleniyor sayısına dahil edildi. Elenen bilgi fişleri yeni bir kart oluşturmaz; kendi bilgilendirme mesajları korunur.

Kart arka planları sırasıyla mavi-gri, mavi, yeşil, kırmızı ve amber tonlarında; yazı/çerçeve renkleri açık ve koyu temalara göre ayarlanır. Mevcut dar/geniş ekran ve büyük yazı widget testleri yeni sırayı, birleşik sayıları, sıfır durumunda aynı yüksekliği ve ayrı arka plan renklerini kapsayacak şekilde güncellendi.


Kart renkleri daha belirgin dolgu tonlarına güncellendi: açık temada 700, koyu temada 800 tonları kullanılır. Başlık ve sayılar beyaz; sarı/amber kontrol kartında kontrast için koyu renktedir.
