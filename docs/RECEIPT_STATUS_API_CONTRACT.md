# MyFişApp fiş durumları ve toplu Excel aktarımı

Bu belge uygulanan backend sözleşmesidir. Endpoint yolları uygulama köküne göredir; hepsi mevcut Bearer kimlik doğrulamasını kullanır. Excel **backend** tarafından ExcelJS ile üretilir ve mevcut kullanıcı çalışma kitabına S3 üzerinde eklenir. Frontend Excel üretmez veya aktarım sonucunu beyan etmez. Hızlı tarama ve otomatik aktarım bu kapsamda değildir.

## Durumlar ve alanlar

`processingStatus`: `PENDING`, `PROCESSING`, `COMPLETED`, `REVIEW_REQUIRED`, `FAILED`.

`exportStatus`: `NOT_EXPORTED`, `EXPORTING`, `EXPORTED`, `FAILED`, `UNKNOWN`, `OUTCOME_UNKNOWN`.

`UNKNOWN` yalnızca eski kaydın aktarım geçmişinin bilinmediğini belirtir. `OUTCOME_UNKNOWN` son aktarım denemesinde yazımın başlamış olduğu, fakat sonucunun kesinleştirilemediği durumdur. İkisi de otomatik aktarıma kapalıdır; ayrı filtrelenebilir ve ayrı etiketlenmelidir.

Fiş cevaplarına eklenen alanlar:

```json
{
  "processingStatus": "COMPLETED",
  "exportStatus": "NOT_EXPORTED",
  "canExport": true,
  "cannotExportReason": null,
  "processingError": null,
  "exportError": null,
  "processedAt": "2026-11-30T12:00:00.000Z",
  "exportedAt": null,
  "exportAttemptCount": 0
}
```

Hatalar ayrı nesnelerdir; bir işleme hatası aktarım hatasını ezmez. Örnek:

```json
{
  "errorStage": "EXPORT",
  "errorCode": "EXPORT_FAILED",
  "errorMessage": "AccessDenied"
}
```

`processedAt` son veri doğrulama zamanıdır; `exportedAt` başarılı kalıcı çalışma kitabı yazımından sonra atanır. `exportAttemptCount` yalnızca atomik aktarım rezervasyonu alındığında artar; atlanan seçimler artırmaz. Eski kayıtlarda bilinmeyen tarihler `null`, sayaç cevapta `0` olur (bu değer geçmişte hiç denenmediği garantisi değildir).

`canExport` ortak kontrol ile hesaplanır: işleme `COMPLETED`, veri doğrulaması başarılı ve aktarım `NOT_EXPORTED` veya `FAILED` olmalıdır. Önce işleme durumu, sonra veri hatası, sonra aktarım durumu değerlendirilir. Kullanıcıya ait tutar/kategori kuralları ayrıca aktarım anında uygulanır; bunlar `RULE_VIOLATION` ile bir seçimi atlatabilir. `canExport` rezervasyon veya başarı garantisi değildir.

Doğrulama: şirket, fiş numarası, işlem türü ve ödeme türü boş veya mevcut mapper'ın `Bilinmiyor`/`Bilinmeyen Şirket` yer tutucuları olamaz; geçerli tarih, pozitif sonlu toplam, negatif olmayan ve toplamı aşmayan sonlu KDV gereklidir. KDV oranı 0–100 arasında olmalıdır. Mevcut çoklu KDV doğrulaması (benzersiz oranlar, negatif olmayan tutarlar) yeniden kullanılır. Detay toplamı ana KDV ile bir kuruş toleransla eşleşir. Tek detayın oranı ana oranla eşleşmelidir. Sıfır oran sıfır KDV gerektirir. Oranlardan bulunan brüt tutarlar toplamla, oran başına yarım kuruş KDV yuvarlamasının brüt etkisi (en az iki kuruş) toleransıyla eşleşir; sıfır oranlı detay varsa vergisiz kalan tutara izin verilir. Çözülmemiş OCR uyarısı aktarımı engeller. Eski tek KDV alanları detay dizisine dönüştürülerek kontrol edilir; veri uydurulmaz.

## Endpoint'ler

| Method | Yol | Davranış |
|---|---|---|
| GET | `/receipts` | Mevcut özet dizi, ek veri ve durum/uygunluk alanları |
| GET | `/receipts/listReceiptListItems` | Mevcut tablo dizisi, durum/uygunluk alanları |
| GET | `/receipts/:id` | Fiş detayı, imzalı resim URL'si ve durum/uygunluk |
| POST | `/receipts` | Kaydet; yeni fişte doğrulama ve `NOT_EXPORTED` |
| PATCH | `/receipts/:id` | Alan düzelt, doğrulamayı yeniden çalıştır |
| POST | `/receipts/export` | 1–100 ID ile senkron toplu aktarım ve sonuç kaydı |
| GET | `/receipts/export?year=2026&month=11` | Eski aylık indirme yolu; aşağıdaki uyumluluk notuna bakın |
| POST | `/excel/write` | Mevcut OCR payload'ını kaydet, aynı güvenli aktarım servisini çalıştır |
| POST | `/template/write` | Doğrudan ReceiptData gövdesini kaydet, aynı güvenli aktarım servisini çalıştır |
| GET | `/excel/files` | Mevcut çalışma kitabı listesi |
| GET | `/excel/files/:id/presign` | Mevcut çalışma kitabını yeniden indirmek için URL |
| GET | `/job`, `/job/:jobId`, `/job/:jobId/receipt` | Mevcut iş alanlarına ek işleme durumu/hatası |

### Liste ve filtreler

```http
GET /receipts/listReceiptListItems?year=2026&month=11&processingStatus=COMPLETED&exportStatus=NOT_EXPORTED
```

```json
[
  {
    "id": "507f1f77bcf86cd799439011",
    "businessName": "Market",
    "businessTaxNo": null,
    "transactionDate": "2026-11-01T00:00:00.000Z",
    "receiptNumber": "R1",
    "totalAmount": 120,
    "vatRate": 20,
    "vatAmount": 20,
    "vatBreakdown": [{"vatRate": 20, "vatAmount": 20}],
    "processingStatus": "COMPLETED",
    "exportStatus": "NOT_EXPORTED",
    "canExport": true,
    "cannotExportReason": null,
    "processingError": null,
    "exportError": null,
    "processedAt": "2026-11-30T12:00:00.000Z",
    "exportedAt": null,
    "exportAttemptCount": 0
  }
]
```

Her iki liste endpoint'i tek bir `processingStatus` ve `exportStatus` filtresi kabul eder. Geçersiz enum HTTP 400 döner. `UNKNOWN` filtresi alanı olmayan eski kayıtları da kapsar. İşleme filtresi depolanmış alana uygulanır: migration öncesinde alanı olmayan eski kayıtlar işleme filtresine dahil olmaz; filtresiz cevapta doğrulamadan türetilmiş durumları görünür. Tablo endpoint'inin mevcut `year`, `month`, `businessName`, `receiptNumber`, `transactionDate` filtreleri korunur. `year` dört haneli 1000–9999; `month` 1–12, yıl gerektirir. `/receipts` mevcut `transactionDate` (gg.aa.yyyy veya aa.yyyy) filtresini korur. Özet ve detay cevabı kimliği `_id` olarak, tablo cevabı `id` olarak verir.

### Kaydet ve düzelt

```http
POST /receipts
```

```json
{
  "businessName": "Market",
  "receiptNumber": "R1",
  "totalAmount": 120,
  "vatAmount": 20,
  "vatRate": 20,
  "vatBreakdown": [{"vatRate": 20, "vatAmount": 20}],
  "transactionDate": "2026-11-01",
  "transactionType": "purchase",
  "paymentType": "card"
}
```

HTTP 201 yeni fiş, HTTP 200 aynı kullanıcı/şirket/fiş numarası/tarihli mevcut fiştir. Cevap model alanları (`_id`, zaman damgaları dahil) ve yukarıdaki durum alanlarıdır. Aynı kimlikle POST mevcut fişi **değiştirmez**, yeni kota tüketmez, aktarım geçmişini sıfırlamaz. Güncellemek için PATCH kullanın. Eş zamanlı ekleme unique indeksine takılırsa 409 dönebilir. Kimlik ve durum alanları sunucu tarafından yönetilir; gövdedeki `userId`, durumlar, hata alanları, sayaç ve sistem tarihleri kabul edilmez. Yeni fişin veri kontrolü başarısızsa `REVIEW_REQUIRED` olur; Mongoose zorunlu alan/tür kısıtlarını ihlal eden payload 400 döner. Eksik/başarısız OCR sonuçları mevcut Job kaydında tutulur, yapay bir eksik Receipt kaydı oluşturulmaz.

```http
PATCH /receipts/507f1f77bcf86cd799439011
```

```json
{
  "totalAmount": 120,
  "vatBreakdown": [{"vatRate": 20, "vatAmount": 20}],
  "acknowledgeReview": true
}
```

HTTP 200 cevabı güncellenmiş tam model + durum alanlarıdır. Düzenlenebilir alanlar: `businessName`, `businessTaxNo`, `receiptNumber`, `totalAmount`, `vatAmount`, `vatRate`, `transactionDate`, `transactionType`, `paymentType`, `vatBreakdown`. PATCH tarihini ISO gönderin. Detay verilmiş ve boş değilse ana KDV gönderilmedikçe detay toplamından hesaplanır, tek/çoklu oran alanı güncellenir. `acknowledgeReview: true` kullanıcının OCR uyarılarını inceleyip onayladığını belirtir; `INVALID_SOURCE_DATE` uyarısını kaldırmak için ayrıca gerçek `transactionDate` düzeltmesi gerekir. Onay veri/KDV kontrollerini atlatmaz. Boş düzenleme 400; mevcut olmayan/yabancı fiş 404; aktarılmakta olan veya okuma sonrası eş zamanlı değişmiş fiş 409. Veri düzeltmesi işleme durumunu/hatasını yeniden hesaplar, aktarım geçmişini/hatasını korur. Aktarılmış fiş düzeltilse bile yeniden aktarılamaz.

### Toplu aktarım ve retry

```http
POST /receipts/export
```

```json
{"receiptIds": ["507f1f77bcf86cd799439011", "507f1f77bcf86cd799439012", "507f1f77bcf86cd799439013"]}
```

Örnek HTTP 200 kısmi sonuç:

```json
{
  "status": "completed",
  "results": [
    {
      "id": "507f1f77bcf86cd799439011",
      "status": "success",
      "message": "Satır eklendi.",
      "filePath": "https://example.s3.amazonaws.com/workbook.xlsx?signature=example",
      "sheet": "Kasım 26",
      "row": 4
    },
    {
      "id": "507f1f77bcf86cd799439012",
      "status": "skipped",
      "code": "EXPORT_EXPORTED"
    },
    {
      "id": "507f1f77bcf86cd799439013",
      "status": "failed",
      "code": "EXPORT_FAILED",
      "message": "AccessDenied"
    }
  ]
}
```

İmzalı URL ve satır numarası çalışma zamanında oluşur. Çalışma sayfası mevcut mimaride **aktarım ayına** göre belirlenir; fiş tarihi sütunda korunur. Aynı kullanıcı için tek çalışma kitabı vardır. URL yalnızca seçili fişleri içeren ayrı bir dosya değildir; önceki çalışma kitabını da içerir. Gövdedeki tekrar eden ID'ler bir kez işlenir. Yabancı ve bulunamayan ID'ler ayrıştırılmadan `NOT_FOUND` ile atlanır. Yetkisiz kullanıcıya veri sızdırılmaz. Mevcut supervisor müşteri okuma kapsamı korunur; yeni yazma ve aktarım endpoint'leri yalnızca oturum sahibine aittir.

Akış:

1. MongoDB `_id=userId` benzersiz çalışma kitabı kilidini alır; başka worker kilitliyse HTTP 409 `busy` döner.
2. Her fişte sahiplik, güncel veri/durum, kullanıcı kuralları yeniden kontrol edilir.
3. `updatedAt` ve uygun durumları koşul yapan atomik güncelleme ile `EXPORTING` rezervasyonu alınır, sayaç artar. Düzeltmelerle yarış kaybedilirse `STATE_CHANGED` olur.
4. Mevcut S3 dosyası okunur, satır eklenir ve dosya kalıcı olarak yazılır. Yalnızca `NoSuchKey` yeni dosya oluşturabilir; erişim, bağlantı ve bozuk dosya hataları mevcut dosyayı boş dosyayla değiştirmez.
5. Başarıdan sonra `EXPORTED`/`exportedAt` kaydedilir. Frontend için ayrı sonuç-kaydet endpoint'i yoktur; sonucu backend kaydeder.
6. Kesin biçimde yazım başlamadan oluşan hata `FAILED` olur. S3 yazımı başlamışsa başarısı belirsiz hata `OUTCOME_UNKNOWN` olur. Ortak dosya hatasında kalanlar `BATCH_STOPPED` olarak atlanır; önceden başarılı fişler başarılı kalır. Veri/uygunluk hataları diğerlerini engellemez.

HTTP 409 kilit örneği:

```json
{"status":"busy","results":[{"id":"507f1f77bcf86cd799439011","status":"skipped","code":"WORKBOOK_BUSY"}]}
```

Retry aynı POST endpoint'ine yalnızca tekrar denenebilir fişlerin ID'lerini gönderir. `FAILED` + geçerli `COMPLETED` fiş tekrar denenir; OpenAI/Textract çalışmaz. `EXPORTED`, `EXPORTING`, `UNKNOWN`, `OUTCOME_UNKNOWN` otomatik denenmez. İstemci timeout aldığında önce liste/detayı yenileyin; POST'u körlemesine tekrarlamayın. DB hatası gibi istek düzeyi bir hata HTTP 500 `{ "message": "Export failed", "error": "..." }` verebilir; önceki satırlar yazılmış olabilir, durumu yenileyin.

### Mevcut Excel endpoint'leri ile uyumluluk

`POST /excel/write` gövdesi korunur:

```json
{
  "key": "uploads/user/image.jpg",
  "receiptJson": {
    "businessName":"Market", "businessTaxNo":null, "receiptNumber":"R1",
    "transactionDate":"01.11.2026", "products":[], "totalAmount":120, "kdvAmount":20,
    "vatBreakdown":[{"vatRate":20,"vatAmount":20}],
    "transactionType":{"type":"purchase","kdvRate":20}, "paymentType":"card"
  }
}
```

`receiptJson` JSON string olarak da kabul edilir. `/template/write` aynı iç ReceiptData nesnesini doğrudan gövde olarak alır. Başarı cevabı toplu sonuçtaki tek `success` öğesidir (mevcut `status`, `message`, `filePath`, `sheet`, `row` ve ek `id`). Atlanırsa/kilitliyse 409 toplu cevap; yazım hatasında 500 toplu cevap döner. Mevcut kullanıcı kuralı reddi bu eski endpoint'lerde 200 `{ "status":"error", "message":"..." }` davranışını korur. OCR'dan gelen tarih eksik/geçersizse mapper'ın eski tarih varsayımı korunur ama `INVALID_SOURCE_DATE` uyarısıyla aktarım engellenir. Kaynak Job inceleme istiyorsa inceleme uyarısı fişe taşınır.

`GET /receipts/export` mevcut xlsx dosya cevabını korur ama artık güvenli aktarım yapar ve yalnızca **bu çağrıda başarıyla aktarılan** fişlerin aylık xlsx görünümünü döner. Öncesinde aynı fişler kalıcı S3 kitabına yazılıp durumları kaydedilir. `X-Export-Succeeded` ve `X-Export-Skipped-Or-Failed` sayıları verilir. Hiç başarı yoksa/kilitliyse 409 JSON; ayda 100'den fazla kayıt varsa 400 döner. Bu GET artık yan etkilidir: frontend yeni akışta POST kullanmalıdır. Daha önce aktarılmış fişlerin tekrar indirilmesi için `/excel/files` ve presign yolu kullanılmalıdır; tekrar export çağrılmamalıdır. Dosya cevabının istemciye ulaşmaması kalıcı S3 aktarımını geri almaz.

## İşleme akışı

OCR Job akışı: `PENDING → PROCESSING → COMPLETED | REVIEW_REQUIRED | FAILED`. Eski `queued/processing/done/error`, `receipt`, `needsReview`, `error` alanları korunur. `done` tek başına veri doğrulamasının geçtiği anlamına gelmez. Yeni job'larda ortak doğrulama ve mevcut anomali kontrolü birlikte uygulanır. Eski `done` job'lar açık bir doğrulama kanıtı olmadığından `REVIEW_REQUIRED` gösterilir. Receipt kaydedildiğinde doğrulama yeniden çalışır; Job işleme hatası aşaması (`s3`, `textract`, `openai`, vb.) `processingError` içinde tutulur. `/job` liste ve detaylarında `processingStatus`, `processingError`, `processedAt` eklenir; `/job/:jobId/receipt` de aynı alanları döner. Job'lar kaydedilmiş fiş listesinden ayrıdır; frontend devam eden/başarısız taramaları bu API'den göstermelidir.

Aktarım geçişleri: yeni Receipt `NOT_EXPORTED`; uygun `NOT_EXPORTED | FAILED → EXPORTING → EXPORTED | FAILED | OUTCOME_UNKNOWN`. Düzenleme `REVIEW_REQUIRED/FAILED → COMPLETED` sağlayabilir; otomatik aktarım başlatmaz ve export durumunu sıfırlamaz. İstemci keyfi durum atayamaz.

## Kodlar

| Kod | Açıklama |
|---|---|
| `REQUIRED_FIELD` | Zorunlu metin eksik/yer tutucu |
| `INVALID_DATE` | Tarih eksik/geçersiz |
| `INVALID_AMOUNT` | Toplam/KDV geçersiz |
| `VAT_INCONSISTENT` | KDV detay/oran/toplam tutarsız |
| `EXTRACTION_WARNING` | İncelenmemiş OCR uyarısı |
| `PROCESSING_NOT_COMPLETED` | Fiş tamamlanmış ve doğrulanmış değil |
| `EXPORT_EXPORTED` | Daha önce aktarıldı |
| `EXPORT_EXPORTING` | Aktarım rezervasyonu var |
| `EXPORT_UNKNOWN` | Eski kaydın aktarım geçmişi bilinmiyor |
| `RULE_VIOLATION` | Güncel kullanıcı kuralları izin vermiyor |
| `NOT_FOUND` | Kayıt yok veya kullanıcıya ait değil |
| `STATE_CHANGED` | Atomik rezervasyon öncesi değişiklik |
| `WORKBOOK_BUSY` | Kullanıcı çalışma kitabı kilitli |
| `EXPORT_FAILED` | Yazım başlamadan kesin hata; uygun veriyle tekrar denenebilir |
| `EXPORT_OUTCOME_UNKNOWN` | Son yazım başlamış; sonuç doğrulanmadan retry yapılamaz (`OUTCOME_UNKNOWN` durumunun uygunluk nedeni ve aktarım hata kodu) |
| `BATCH_STOPPED` | Ortak dosya hatasından sonra işlenmedi |
| `PROCESSING_FAILED` | OCR/işleme aşaması başarısız |

`errorStage`: fiş veri hatalarında `VALIDATION`, aktarımda `EXPORT`, Job hatalarında gerçekleşen aşama. HTTP 400 doğrulama mesajları, 401 kimlik doğrulama, 404 detay/patch bulunamadı, 409 çakışma, 500 altyapı hatası için kullanılır. Batch içindeki fiş bazlı başarısızlıklar HTTP 200 içinde raporlanır; `completed` tüm satırların başarılı olduğu anlamına gelmez.

## Eski kayıtlar, migration ve operasyon

Eski fişlerde aktarım geçmişi bulunmaması `UNKNOWN` demektir. Mevcut fişin varlığı, Job'un `done` olması veya kullanıcı çalışma kitabının varlığı aktarım kanıtı değildir. Yeni varsayılan `NOT_EXPORTED` yalnızca yeni kayıt oluşturma yolunda atanır; schema eski kayıtları sessizce dönüştürmez. Eski veriler okunurken doğrulanır fakat tarih/aktarım geçmişi uydurulmaz.

Manuel betik: `src/scripts/migrateReceiptStatuses.ts`. Uygulama başlangıcında çalışmaz. URI'yi doğrulanmış test/staging ortamına dışarıdan verin; URI'yi shell geçmişine yazmayın.

```bash
npx ts-node src/scripts/migrateReceiptStatuses.ts
npx ts-node src/scripts/migrateReceiptStatuses.ts --apply
```

`RECEIPT_STATUS_MIGRATION_URI` zorunludur. İlk komut dry-run sayım yapar, ikinci komut yalnızca eksik durumları ekler. Eski export daima `UNKNOWN`; processing ortak doğrulamaya göre belirlenir, bilinmeyen processedAt `null` olur. Sayaç ve exportedAt uydurulmaz. `updatedAt` ve eski durumlar eşleşmiyorsa değişmiş kayıt atlanır. İdempotenttir; kayıt silmez, finansal verileri değiştirmez. Bu geliştirmede hiçbir ortamda çalıştırılmamıştır; production'da çalıştırılmamalıdır. Aktarım akışına geçmeden migration ve indeks kurulumu staging'de doğrulanmalı, yedek alınmalıdır. Mevcut fiş benzersizlik indeksi korunur; yeni kullanıcı/durum indeksi eklenmiştir. MongoDB kilidi `_id` benzersizliğini kullanır, çok doküman transaction gerektirmez.

S3 ve MongoDB tek transaction paylaşmaz. Process çökmesi `EXPORTING` ve kalıcı kilit bırakabilir; belirsiz upload `OUTCOME_UNKNOWN` ve kilit bırakır. Kilitte otomatik TTL/lease yoktur; yavaş bir worker'ın eski dosyayı sonradan yazması riskini önlemek için otomatik açılmaz. Kurtarma: önce ilgili worker'ın durduğunu ve devam eden S3 isteği olmadığını doğrulayın; S3 sürümleri/fiş kimliği/tarih/tutarlarla çalışma kitabını ve DB'yi mutabık hale getirin; fiş durumunu yalnızca kanıta göre düzeltin, en son `excelexportlocks` koleksiyonundaki kullanıcı `_id` kilidini kaldırın. Aktarım yapılmadığı kanıtlanmadan `NOT_EXPORTED/FAILED` atanmaz. Bu işlem için public endpoint yoktur. Otomatik crash recovery bu kapsamda uygulanmamıştır. Canlı Mongo/S3 üzerinde entegrasyon ve çökme testi bu oturumda çalıştırılmamıştır; birim testleri bağımlılıkları mock eder.

## Frontend değişiklikleri

- İşleme ve aktarım etiketlerini ayrı gösterin; Job'ları Receipt kayıtlarıyla karıştırmayın.
- Yalnızca `canExport=true` fişleri seçilebilir yapın; diğerlerinde nedeni ve ayrı hata alanlarını gösterin.
- Seçili ID'leri POST `/receipts/export` ile gönderin. Her `results` öğesini ayrı gösterin, tüm listeyi başarı varsaymayın.
- İşlem sırasında butonu devre dışı bırakın, 409'da durumu yenileyin. Kesilen istekte de önce liste/detayı sorgulayın.
- `FAILED` export ve geçerli veriler için aynı POST ile retry sunun; OpenAI analizini tekrar başlatmayın.
- `UNKNOWN`, `OUTCOME_UNKNOWN` veya kalmış `EXPORTING` için otomatik retry sunmayın; operasyonel inceleme gereklidir.
- Kullanıcı düzeltmesini PATCH ile kaydedin, dönen yeni doğrulama/uygunluğu kullanın. OCR uyarı onayını açık kullanıcı eylemi olarak gönderin.
- Başarılı dosyayı `filePath` URL'sinden indirin; daha sonra yeniden indirmede mevcut dosya/presign API'sini kullanın.
- İstemciden export sonucu/status yazmaya çalışmayın. Frontend kodu bu repository'de değiştirilmemiştir.
