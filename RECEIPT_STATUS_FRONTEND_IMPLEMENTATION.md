# Fiş durumları ve toplu Excel aktarımı – Frontend

## Kapsam ve mimari

`docs/RECEIPT_STATUS_API_CONTRACT.md` bütünüyle esas alındı. Mevcut StatefulWidget/mixin/setState yapısı, tema, Türkçe metinler, Dio/Bearer istemcisi, aylık fiş grupları ve istemci tarafındaki sayfalama korundu. Yeni bağımlılık eklenmedi; backend, kullanıcı verileri ve yerel ayarlar değiştirilmedi. Commit/push yapılmadı.

## Değiştirilen ve eklenen dosyalar

- `lib/model/receipt_status.dart`: ortak durum/hata modeli, Türkçe hata kodları, durum filtreleri.
- `lib/model/receipt_export.dart`: fiş bazlı sonuçlar, sonuç sayıları, çalışma kitabı bağlantısı.
- `lib/feature/model/receipt_model.dart`, `lib/feature/model/receipt_detail_model.dart`, `lib/model/receipt_summary.dart`, `lib/model/receipt_detail.dart`: ortak durum verisi; detayda normalize kimlik, vergi numarası ve OCR uyarıları.
- `lib/app/services/receipt_api_service.dart`: senkron toplu aktarım, tekrar istek koruması, tam model döndüren PATCH, galeride eksik uygunluğu detaydan yenileme.
- `lib/app/services/excel_service.dart`: mevcut tekli aktarımda güvenli hata mesajları, batch hata yanıtlarını değerlendirme ve belirsiz sonuçta yeniden gönderimi durdurma.
- `lib/app/services/job_polling_service.dart`: yeni terminal işleme durumları ve eski `error` durumu; düz ve `job` içinde cevap desteği.
- `lib/feature/page/receipt_gallery_page.dart`, `lib/feature/controller/receipt_gallery_controller.dart`, `lib/feature/view/receipt_gallery_view.dart`: durum filtresi, seçim state'i, yenileme ve işlem sırasında etkileşim kilidi.
- `lib/feature/widget/receipt_gallery/recgal_export_controls.dart`: sayaçlar, seçim kontrolleri, aktarım ve sonuç modalı.
- `lib/feature/widget/receipt_gallery/recgal_list_tile.dart`, `lib/feature/widget/receipt_gallery/recgal_build_search_result.dart`: normal ve arama listesinde ortak satır/seçim/durum görünümü.
- `lib/feature/widget/receipt_status_badges.dart`: ayrı ikonlu işleme ve aktarım etiketleri; ayrı hata açıklamaları.
- `lib/feature/widget/receipt_edit_dialog.dart`: kaydedilmiş fişin temel alanları ve çoklu KDV düzeltmesi, açık OCR inceleme onayı.
- `lib/feature/page/receipt_detail_page.dart`, `lib/feature/widget/receipt_detail/recdet_builder.dart`: durum etiketleri ve tam düzenleme ekranına erişim.
- `lib/feature/widget/receipt_jobs_dialog.dart`: fişlerden ayrı, salt okunur OCR işlem listesi.
- `lib/feature/page/receipt_result_page.dart`, `lib/feature/controller/receipt_result_controller.dart`, `lib/feature/widget/receipt_result/recres_item_state.dart`: Job processingStatus/processingError desteği; eski done kaydını doğrulanmış kabul etmeme.
- `test/receipt_status_export_test.dart`, `test/receipt_selection_scope_test.dart`: yeni birim/widget testleri.
- `test/receipt_job_review_test.dart`: yeni sözleşmeye uygun eski done ve yeni Job durum testleri.

## Veri modelleri

Dört fiş modelinde `receiptStatus` üzerinden `processingStatus`, `exportStatus`, `canExport`, `cannotExportReason`, `processingError`, `exportError`, `processedAt`, `exportedAt`, `exportAttemptCount` taşınır. İşleme ve aktarım hataları bağımsızdır. Hataların aşama/kod/mesajı saklanır; teknik mesaj kullanıcıya basılmaz. `_id`/`id` normalize edilir. Eksik aktarım durumu `UNKNOWN`, eksik canExport false olur; eski kayıtlar NOT_EXPORTED sayılmaz. Eksik tarih null, sayaç 0 olarak tutulur; geçmiş hakkında çıkarım yapılmaz.

## Endpoint'ler

Mevcut API istemcisi uygulama köküne `/api` öneki eklediği için aşağıdaki yollar kodda `/api/...` şeklindedir:

- GET `/receipts/listReceiptListItems`: kaydedilmiş fişler; mevcut aylık gider ekranındaki year/month çağrıları korunur.
- GET `/receipts/:id`: detay ve galeride canExport eksikse güncel uygunluk sorgusu.
- PATCH `/receipts/:id`: düzenlenebilir alanlar, ISO tarih ve yalnız açık kullanıcı onayında acknowledgeReview=true.
- POST `/receipts/export`: 1–100 benzersiz receiptIds; senkron sonuç.
- GET `/job` ve mevcut GET `/job/:jobId`: OCR işleri; bu kayıtlar seçime/aktarıma katılmaz.
- Mevcut POST `/excel/write`: açık kullanıcı aksiyonuyla tekli OCR aktarımı korunur.
- Mevcut GET `/excel/files`, GET `/excel/files/:id/presign`: çalışma kitabını yeniden indirme; supervisor için mevcut salt okuma yolları korunur.

Kaynak taramasında GET `/receipts/export` veya POST `/template/write` kullanan frontend entegrasyonu bulunmadı. Yan etkili eski GET yolu eklenmedi. Mevcut Excel dosyaları sayfası zaten files/presign kullanıyor. Kullanılmayan template/write için yeni bir akış üretilmedi.

## Ekran ve seçim davranışı

Firma, tarih, tutar, detay/görsel navigasyonu ve aylık gruplama korunur. İşleme ve Excel etiketleri ikon/metinle gösterilir. Hata ayrıntıları iki ayrı başlıkla açılır. Mevcut arama ve tarih aralığı korunmuş, fiş numarası da aramaya eklenmiştir.

Tümü, Aktarılabilir, Kontrol gerekli, Hatalı, Aktarılan, Eski aktarım geçmişi bilinmiyor ve Son aktarım sonucu belirsiz filtreleri yüklenmiş liste üzerinde uygulanır. Hatalı filtresi iki bağımsız durumun birleşimidir; backend'e desteklenmeyen çoklu enum veya canExport sorgusu gönderilmez. Mevcut API tüm listeyi yükler; aylık 10 satırlık sayfalama görünüm katmanındadır. Sayaçlar açıkça **yüklenen filtre kapsamını** belirtir.

Seçim, yalnız backend canExport=true ve sözleşmeye uygun COMPLETED + NOT_EXPORTED/FAILED/UNKNOWN kaydında açılır. Çelişkili veya eksik durumlar güvenli şekilde kapalıdır. Disabled checkbox yanında neden görünür. Tümünü seç, mevcut arama/tarih/durum kapsamındaki yüklenmiş kayıtları, görünüm sayfaları arasında da, en fazla 100 benzersiz kimlikle seçer. Seçim sayısı ve tutarı gösterilir; tek seçimle tekli aktarım da yapılabilir. Filtre değişimi ve yenileme seçimleri temizler; POST öncesi seçimler güncel kapsam ve uygunlukla yeniden karşılaştırılır. Yenileme başarısızsa eski verilerle aktarım açılmaz. Supervisor müşteri kapsamında seçim ve OCR yazma aksiyonları gösterilmez; detay düzenleme de kapalıdır.

## Aktarım ve hata yönetimi

Aktarım sırasında buton ve liste etkileşimi kapalıdır. Yüzde/progress/polling üretilmez. HTTP 200 ve completed üst durumu başarı varsayılmaz: her results öğesi success/failed/skipped olarak değerlendirilir. Modal seçilen, başarılı, başarısız ve atlanan sayıları ile sorunlu fişleri ve Türkçe açıklamalarını gösterir. Eksik sonuçlar da açıkça belirtilir.

Başarıda backend filePath bağlantısından çalışma kitabı tek aksiyonla açılır; kullanıcıya önceki kayıtlarını da içerdiği söylenir. Her başarılı fiş için ayrı indirme yapılmaz. Sonradan yeniden indirme mevcut Excel Dosyaları sayfasından yapılır.

409/busy sonucu gösterilir; 500/timeout/bağlantı hatasında sonuç belirsiz kabul edilir. Her durumda backend listesi yeniden yüklenir. POST otomatik tekrarlanmaz ve istemci EXPORTED atamaz. Yeniden deneme, listede yeni uygunluğu doğrulanmış fişin tekrar seçilmesidir; OUTCOME_UNKNOWN/EXPORTING seçilemez. UNKNOWN yalnız backend canExport=true olduğunda seçilir ve aktarım öncesi mükerrer kayıt uyarısı onaylanır. OCR yeniden başlatılmaz. Eski excel/write hata/belirsizlik durumunda liste yenilenir ve aynı servis oturumunda aynı kaynak yeniden gönderilmez; kullanıcı kaydedilmiş Fişler kaydına yönlendirilir. Eski status=error ve yeni batch hata yanıtları başarı sayılmaz.

## Düzeltme ve OCR

REVIEW_REQUIRED/FAILED dahil kaydedilmiş fişler düzenlenebilir. PATCH yanıtındaki tam güncel model detay ekranına uygulanır; galeriden dönünce liste yeniden sorgulanır. Çoklu KDV editörü korunur. Kullanıcı gerçek fiş tarihini ISO biçiminde girer. OCR onay kutusu başlangıçta kapalıdır; yalnız işaretlenirse acknowledgeReview gönderilir. Backend doğrulama kuralları yeni toplu aktarım için istemcide tekrar kurulmaz. Düzeltme otomatik aktarım başlatmaz. EXPORTED kayıtta Excel'in otomatik güncellenmediği ve tekrar aktarım olmayacağı açıklanır.

Job yeni processingStatus ve processingError değerleri mevcut iş takip akışında kullanılır. Eski done tek başına doğrulama kanıtı sayılmaz. OCR işleri ayrı modalda gösterilir; Receipt oluşmamış başarısız iş için yapay fiş oluşturulmaz.

## Testler ve doğrulama

Son çalıştırma sonuçları aşağıya eklenmiştir. Yeni testler; eski/null modeller, bağımsız hatalar, Türkçe mesajlarda teknik bilgi sızdırmama, tüm seçim kuralları, hata filtresi birleşimi, tekli/çoklu seçim, temizleme, 100 sınırı, kimlik tekilleştirme, aynı anda ikinci POST engeli, başarı/kısmi/skipped, 409 WORKBOOK_BUSY, 500/timeout sonrası GET yenilemesi ve tek POST, düzeltmede ISO tarih/onayın yalnız açık aksiyonla gönderilmesi, filtre/yenileme sonrası seçim temizliği, supervisor salt okuma, eksik uygunluk sorgusu ve files/presign yeniden indirmesini kapsar. Başarı senaryosu 400×900 mantıksal piksel mobil yerleşimde de çalıştırılır.

Mevcut tüm testler ayrıca çalıştırılır: tekli Excel, çoklu KDV, fotoğraf yaşam döngüsü, OCR incelemesi ve uygulama regresyonları dahildir. Ağ yanıtları mock edilir; canlı backend/S3 kullanılmaz.

## Manuel doğrulama ve backend sınırları

- Staging'de gerçek Bearer oturumu, migration sonrası eski kayıtlar ve yeni durumların tam alanları doğrulanmalı.
- Gerçek Excel dosyasının mobil/masaüstü açılması, imzalı URL süresi, dosya izinleri ve çalışma kitabı içeriği cihazda denenmeli.
- Gerçek eşzamanlı kilit, ağ kesilmesi, kısmi S3 sonucu ve supervisor yetkileri staging'de doğrulanmalı.
- INVALID_SOURCE_DATE uyarısında gerçek tarihi değiştirme ve açık OCR onayı sonrası backend'in yeniden doğrulaması gerçek kayıtla denenmeli.
- `/job` liste yanıtının zarfı sözleşmede örneklenmiyor. Dizi veya `{jobs: [...]}` okunur; başka biçim güvenli yükleme hatası verir. Staging'de doğrulanmalıdır; alternatif endpoint uydurulmadı.
- OUTCOME_UNKNOWN/EXPORTING ve kalıcı çalışma kitabı kilidi için public kurtarma endpoint'i yoktur. Uygulama otomatik retry/kilit açma sunmaz; backend operasyonel doğrulama gerekir.
- `/template/write` bu frontend'de kullanılmadığından canlı uyumluluk testi yapılamadı.
- Eksik canExport bulunan eski liste cevabında galeride detaylar sırayla sorgulanır; çok büyük eski veri kümelerinde ek istek maliyeti vardır. Liste cevabının sözleşmedeki alanları sağlaması bu maliyeti kaldırır.

### Çalıştırma sonuçları

- `flutter analyze --no-pub`: **No issues found**.
- `flutter test --no-pub`: **108 test başarılı**.
- Son düzenlemelerden sonra `flutter test --no-pub test/receipt_status_export_test.dart test/receipt_selection_scope_test.dart test/receipt_job_review_test.dart`: **24 test başarılı**.
- `git diff --check`: temiz.
- Canlı backend/S3 ve gerçek cihaz indirme testi çalıştırılmadı; yukarıdaki manuel doğrulamalar geçerlidir.


## UNKNOWN / OUTCOME_UNKNOWN uyarlaması

Backend'in hazır olduğu kullanıcı tarafından bildirilen yeni davranış esas alındı:

- `UNKNOWN`: Eski aktarım geçmişi bilinmiyor. İstemci uygunluğu üretmez; yalnız `canExport=true`, `processingStatus=COMPLETED` ise seçim açılır. Eksik/false uygunluk kapalı kalır.
- `OUTCOME_UNKNOWN`: Son aktarımın sonucu belirsiz. `canExport=true` çelişkili gelse dahi seçim ve yeniden aktarım kapalıdır; `EXPORT_OUTCOME_UNKNOWN` açıklaması gösterilir.
- İki durumun etiketleri, ikonları ve filtreleri ayrıdır.
- Seçili UNKNOWN fiş varsa POST öncesinde kaç fişin eski geçmişinin bilinmediği ve Excel’de mükerrer kayıt oluşturabileceği açıklanır. Kullanıcı “Anladım, Aktar” ile onaylamadan istek gönderilmez. Vazgeçince seçim korunur; aynı anda ikinci aktarım engeli devam eder.
- Endpoint veya request alanı eklenmedi; istek yine yalnız receiptIds içerir. Timeout/500 durumunda otomatik tekrar gönderim yoktur.
- **Sözleşme farkı:** Bu uyarlama sırasında yerel `docs/RECEIPT_STATUS_API_CONTRACT.md` hâlâ eski UNKNOWN kurallarını içeriyordu; backend'e ait sözleşme dosyası frontend tarafından değiştirilmedi. Güncel backend dokümanı repository'ye ayrıca senkronize edilmelidir.
- Birim/widget testleri eski UNKNOWN seçimi, canExport=false engeli, OUTCOME_UNKNOWN engeli/filtre/mesajı ve kullanıcı onayının kabul/iptal yollarını kapsayacak şekilde güncellendi.

Uyarlama doğrulaması: `flutter test --no-pub test/receipt_status_export_test.dart test/receipt_selection_scope_test.dart` ile **17 test başarılı**; `flutter analyze --no-pub` temiz; `git diff --check` temiz. Canlı backend aktarımı yapılmadı.

## Eski kayıtların açık kullanıcı talebiyle manuel seçimi

Önceki uygunluk kuralına kullanıcı isteğiyle dar bir istisna eklendi: `processingStatus=COMPLETED`, `exportStatus=UNKNOWN` ve backend'in tek engel nedeni `cannotExportReason=EXPORT_UNKNOWN` olduğunda `canExport=false` olsa da manuel seçim açılır. Aktarılabilir filtresi ve sayacı bu manuel seçilebilir kayıtları da kapsar. OCR/KDV/veri hataları, eksik uygunluk bilgisi ve `OUTCOME_UNKNOWN` bu istisnaya girmez. Mükerrer kayıt onayı korunur.

Bu, mevcut API sözleşmesindeki canExport kuralından kullanıcı tarafından istenen bir frontend istisnasıdır. Backend kaynak kodunda uygunluk ve atomik rezervasyon hâlâ yalnız NOT_EXPORTED/FAILED kabul ediyor; dolayısıyla frontend seçim/onayı çalışsa da mevcut backend UNKNOWN isteğini EXPORT_UNKNOWN ile atlayacaktır. Backend değiştirilmedi. Kalıcı aktarım için backend'in de UNKNOWN manuel aktarımını desteklemesi gerekir; yeni endpoint veya request alanı uydurulmadı.
