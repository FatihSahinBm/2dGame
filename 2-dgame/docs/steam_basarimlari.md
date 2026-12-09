# Steam Başarımları ve İstatistikleri (2D-107)

Başarımlar ve Steam istatistikleri tek bir servis üzerinden yönetilir:
`AchievementService` (`scripts/autoloads/achievement_service.gd`). Steam bağlantısı
`SteamService` üzerinden kurulur (bkz. `docs/steam_entegrasyonu.md`).

| Dosya | Görevi |
| --- | --- |
| `data/steam/achievements.json` | **Tek eşleme tablosu**: API adları, koşullar, gizlilik, panel metinleri, istatistikler |
| `scripts/components/achievement_rules.gd` | Tabloyu okur ve doğrular, koşulları değerlendirir, ilerleme ve yüzde kuralları |
| `scripts/components/achievement_store.gd` | Yerel kayıt (`user://achievements.json`) |
| `scripts/autoloads/achievement_service.gd` | Oyun olaylarını dinler, başarımı açar, Steam'e gönderir, hataları kaydeder |
| `verify_achievements.gd` | Doğrulama testi |

## Steamworks paneline girilecekler

`app_id` şu an 480 (Valve'ın test uygulaması). 480'de bu adlar tanımlı olmadığından, gerçek App ID
alınana kadar Steam'e gönderim **başarısız** olur ve başarımlar yerelde bekler (aşağıdaki hata kuralına bakın).

Gerçek App ID alınınca:

1. `data/steam/steam_config.json` içindeki `app_id` değerini değiştir.
2. Steamworks → App Admin → Stats & Achievements bölümüne aşağıdaki **API Name** değerlerini **birebir aynı**
   gir; görünen ad ve açıklamalar tablodaki `name`/`desc` (Türkçe) ve `name_en`/`desc_en` (İngilizce) alanlarından
   alınır. `hidden: true` olanlarda "Hidden" işaretlenir. Her başarım için açık/kapalı simge gerekir.
3. İstatistikleri **INT** türünde, **Increment Only** işaretli olarak gir.
4. Değişiklikleri **yayınla** (Publish). Yayınlanmamış adlar için Steam `false` döner.
5. Oyunu Steam açıkken çalıştır: açılışta tablodaki her ad Steam'e sorulur; panelde olmayan her ad için
   `[Başarım] Steamworks'te tanımlı değil: <AD>` uyarısı çıkar. Uyarı yoksa adlar birebir eşleşiyor demektir.

### Başarımlar

| API Name | Gizli | Ad (tr / en) | Koşul |
| --- | --- | --- | --- |
| `ACH_BOSS_TREX` | | Kadim Avcı / Ancient Hunter | T-Rex yenildi (`trex`) |
| `ACH_CHAPTER_1` | | İlkel Vadi / Primeval Valley | Bölüm 1 tamamlandı (`chapter_1`) |
| `ACH_COMMANDER_RESCUED` | | Kimse Geride Kalmaz / No One Left Behind | Pusudaki komutan sağ kurtarıldı |
| `ACH_BOSS_BLOOD_KNIGHT` | | Köprünün Bekçisi / Keeper of the Bridge | Eflak Kan Şövalyesi yenildi (`blood_knight`) |
| `ACH_BOSS_VLAD` | | Kazıklı'nın Sonu / The Impaler's End | Vlad yenildi (`vlad`) |
| `ACH_CHAPTER_2` | | Kan Surları / Walls of Blood | Bölüm 2 tamamlandı (`chapter_2`) |
| `ACH_BOSS_PHARAOH` | | Güneş Tahtı / The Sun Throne | Lanetli Firavun Kral yenildi (`pharaoh`) |
| `ACH_CHAPTER_3` | | Lanetli Firavun / The Cursed Pharaoh | Bölüm 3 tamamlandı (`chapter_3`) |
| `ACH_BOSS_BUTCHER` | | Sığınaktaki Kasap / Butcher in the Bunker | Cani Komutan yenildi (`butcher_commander`) |
| `ACH_CHAPTER_4` | | Demir Kalp / The Iron Heart | Bölüm 4 tamamlandı (`chapter_4`) |
| `ACH_BOSS_AI_LORD` | evet | Makinedeki Hayalet / Ghost in the Machine | AI Lord yenildi (`ai_lord`) |
| `ACH_CHAPTER_5` | evet | Kırık Kılıç / The Shattered Sword | Bölüm 5 tamamlandı (`chapter_5`) |
| `ACH_FIRST_SACRIFICE` | evet | Kanla Ödenen / Paid in Blood | İlk müttefik kurbanı |
| `ACH_ENDING_REDEMPTION` | evet | Kefaret / Redemption | Bölüm 5 bitti **ve** kayıtlı son "redemption" |
| `ACH_ENDING_GOD_KING` | evet | Tanrı-Kral / God-King | Bölüm 5 bitti **ve** kayıtlı son "god_king" |
| `ACH_UNTAINTED` | | Lekesiz Ruh / Untainted Soul | Bölüm 5 bitti **ve** yozlaşma 0 |
| `ACH_HEART_COMPLETE` | | Kalbin Parçaları / Pieces of the Heart | 5 kalp parçası (ilerleme 1 adımlı) |
| `ACH_CODEX_HALF` | | Meraklı Kâşif / Curious Explorer | Kodeksin %50'si (ilerleme %10 adımlı) |
| `ACH_CODEX_COMPLETE` | | Zamanın Kâtibi / Scribe of Time | Kodeksin %100'ü (ilerleme %10 adımlı) |

### İstatistikler

| API Name | Kaynak |
| --- | --- |
| `STAT_BOSSES_DEFEATED` | Yenilen farklı boss sayısı |
| `STAT_CHAPTERS_COMPLETED` | Tamamlanan bölüm kimliği sayısı |
| `STAT_HEART_PIECES` | Kalp parçası |
| `STAT_CODEX_UNLOCKED` | Açılan kodeks kaydı |
| `STAT_ALLIES_SACRIFICED` | Kurban edilen müttefik |

İstatistikler bir oyunda ulaşılan **en yüksek** değerdir ve yalnızca artar: daha geride bir kayıt yuvası
yüklenince Steam'deki değer geri gitmez. Bu yüzden panelde "Increment Only" işaretlenir.

## Tetikleme kuralları

- Bir başarım yalnızca **tablodaki koşullarının tamamı** sağlanınca açılır (koşullar VE ile bağlanır).
- Koşullar oyun durumundan (GameState, PlayStats, CodexManager) okunur; değerlendirme şu olaylarda yapılır:
  bölüm tamamlama, son kaydı, kalp parçası, komutanın kurtarılması (`GameState.progress_changed`),
  müttefik kurbanı/öldürme, yozlaşma değişimi, boss yenme ve öğe toplama (`PlayStats.stats_changed`),
  kodeks kaydı açılması, kayıt yükleme. Aynı karedeki olaylar tek değerlendirmede toplanır.
- Yeni bir koşul türü eklemek: `achievement_rules.gd` içinde `CONDITION_TYPES` ve `_condition_met`.
  Oyun durumunda yeni bir değer gerekiyorsa `snapshot_from` içine eklenir.
- Yeni bir boss eklenince `PlayStats.record_boss_defeated("<id>")` çağrılmalı ve tabloya bir başarım
  eklenmeli; `verify_achievements.gd` oyundaki her boss için başarım olduğunu denetler.

## Gizli başarım kuralı

Bir başarım şu durumlarda gizli (`hidden: true`) olur:

- Adı veya açıklaması hikâyenin sonunu ya da bir sürprizi açık ediyorsa (son bölüm, son boss, sonlar).
- Oyuncunun ahlaki açıdan karanlık bir seçimini ödüllendiriyorsa (kurban, Tanrı-Kral sonu); listede
  görünmesi oyuncuyu o seçime yönlendirmesin diye.

Erken bölüm bossları, bölüm bitirme, toplama ve "iyi" seçimler görünür kalır. Gizli başarımın açıklaması
yine de koşulu doğru anlatır; Steam yalnızca açılana kadar gizler.

## Oyun içi ilerleme yüzdesi kuralı

- `AchievementService.get_completion_percent()` = açılan başarım / tablodaki toplam başarım × 100,
  **aşağı yuvarlanır**. Gizli başarımlar toplama dahildir. %100 yalnızca hepsi açıldığında görülür.
- Başarımlar kayıt yuvasına değil kuruluma/hesaba bağlıdır; yuva silinse de yüzde düşmez.
- Sayaçlı başarımlarda (`progress` alanı) Steam'e ilerleme bildirimi yalnızca **oturum içinde artan**
  ve **daha önce gösterilmemiş** bir adımda yapılır; her açılışta aynı bildirim çıkmaz. Adım büyüklüğü
  `step` alanıyla belirlenir (kalp parçası 1, kodeks %10).

## Hata kuralı

- Steam yoksa (bağımsız mod) başarım **yerelde açılır** ve `user://achievements.json` içinde "bekliyor"
  olarak saklanır; bu bir hata sayılmaz. Steam hazır olunca bekleyenler gönderilir.
- `setAchievement`, `setStatInt` veya `storeStats` başarısız olursa, ya da Steam kaydın başarısız olduğunu
  bildirirse (`user_stats_stored` sonucu 1 değil), oyun akışı etkilenmez: başarım bekliyor kalır ve
  60 saniyede bir yeniden denenir.
- Her hata `[Başarım]` önekiyle oturumda **bir kez** uyarı olarak yazılır ve son 50 hata
  `AchievementService.get_error_log()` ile okunabilir.
- Başarım Steam'e ancak `user_stats_stored` "OK" sonucu gelince gönderilmiş sayılır.
- Steam'de başka bir cihazda açılmış başarımlar, Steam hazır olduğunda yerel kayda alınır.
- İstatistikler en sık 30 saniyede bir saklanır (Steam'in hız sınırı); başarım açılınca hemen saklanır,
  oyundan çıkarken bekleyenler gönderilir.

## Kullanılan Steamworks çağrıları (GodotSteam 4.24)

| Çağrı | Kullanım |
| --- | --- |
| `getAchievement(name) -> {ret, achieved}` | Açılışta adın panelde olup olmadığını ve Steam'deki durumu sorar |
| `setAchievement(name) -> bool` | Başarımı açar (Steam belleğinde) |
| `setStatInt(name, value) -> bool` | İstatistiği mutlak değer olarak yazar |
| `storeStats() -> bool` | Değişiklikleri sunucuya gönderir; bildirim penceresi bununla çıkar |
| `indicateAchievementProgress(name, current, max) -> bool` | İlerleme bildirimi |
| sinyal `user_stats_stored(game_id, result)` | Gönderim sonucu; `result == 1` başarılı |

SDK 1.61 ve sonrasında istatistikler Steam başlatılırken kendiliğinden yüklenir; ayrıca
`requestCurrentStats` çağrısı gerekmez.

## Doğrulama durumu

Doğrulandı (`verify_achievements.gd`, başsız): tablo bütünlüğü ve oyun koduyla eşleşme, koşul kuralları,
Steam yokken yerel açma, sahte Steam ile gönderim/onay/yeniden deneme, panelde olmayan ad ve başarısız
gönderim hataları, istatistiklerin yalnızca artması, ilerleme bildirimi kuralları, yerel kayıt, ve gerçek
oyun olaylarının (boss, bölüm, komutan, kurban, son) servise ulaşması.

Doğrulanmadı: gerçek Steam'e gönderim. Bunun için gerçek App ID ve panelde tanımlı, yayınlanmış
başarımlar gerekir. Kontrol: Steam açıkken bir başarım koşulunu sağla; Steam bildirim penceresi çıkmalı
ve konsolda `[Başarım]` uyarısı olmamalı.
