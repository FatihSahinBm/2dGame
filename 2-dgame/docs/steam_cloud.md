# Steam Cloud kayıt eşitlemesi (2D-108)

Kayıtlar **Steam Auto-Cloud** ile eşitlenir. Oyun kodu Steam Remote Storage API'sini çağırmaz. Steam,
oyun açılmadan önce bulut dosyalarını indirir ve oyun kapandıktan sonra değişenleri yükler. Bulut kapalıysa,
Steam yoksa ya da bağlantı kurulamıyorsa oyun aynı dosyalarla yerel olarak çalışır; kodda ayrı bir
"bulut kapalı" yolu yoktur.

**Neden Auto-Cloud:**

- Kayıt sistemi (`SaveManager`) zaten atomik yazma, yedek ve bütünlük doğrulaması yapıyor.
- Auto-Cloud bunlara dokunmadan dosya düzeyinde eşitleme ekliyor.
- Remote Storage, kayıt yazma yolunu Steam API'sine bağlardı ve Steam olmadan çalışmayı zorlaştırırdı.

## Eşitlenen dosyalar

Godot'nun `user://` klasörü (`project.godot`: `config/name="2dgame"`, özel kullanıcı klasörü yok):

| İşletim sistemi | `user://` | Steam kökü (Root) |
| --- | --- | --- |
| Windows | `%APPDATA%\Godot\app_userdata\2dgame\` | `WinAppDataRoaming` + `Godot/app_userdata/2dgame` |
| Linux / Steam Deck | `~/.local/share/godot/app_userdata/2dgame/` | `LinuxXdgDataHome` + `godot/app_userdata/2dgame` |
| macOS | `~/Library/Application Support/Godot/app_userdata/2dgame/` | `MacAppSupport` + `Godot/app_userdata/2dgame` |

Linux'ta klasör adı küçük harfle `godot` olur; bu yüzden **Root Override** gerekir. `XDG_DATA_HOME`
tanımlı değilse Steam de Godot da `~/.local/share` kullanır.

| Dosya | Eşitlenir mi | Neden |
| --- | --- | --- |
| `savegame_slot_1.json`, `_2`, `_3` | **Evet** | Oyuncu ilerlemesi. |
| `savegame_slot_N_backup.json` | Hayır | Cihaza özel kurtarma kopyası. Eşitlenirse bozuk bir kaydın yedeği başka cihazda iyi yedeğin üzerine yazılabilir. |
| `savegame_slot_N_tmp.json` | Hayır | Yazma sırasında kısa süre var olur. |
| `device/` (cihaz kopyaları, `*_discarded.json`) | **Hayır, asla** | Çakışma korumasının bu cihazdaki referansı. Eşitlenirse koruma çalışmaz. |
| `game_settings.json` | Hayır | Çözünürlük, tuş/kol atamaları, ses: cihaza özel. |
| `achievements.json` | Hayır | Başarımlar Steam sunucusunda tutulur. Açılışta Steam'den çekilir (`AchievementService.on_steam_ready`) ve kayıttaki ilerlemeden yeniden hesaplanır. |

### Steamworks paneli (App Admin → Steam Cloud)

1. **Byte quota per user:** `10485760` (10 MB). Yuva dosyaları KB düzeyindedir; pay bolca yeterli.
   **Number of files allowed per user:** `10`.
2. **Root Paths:** her yuva için ayrı bir satır. `*` kullanılmaz, çünkü `savegame_slot_*.json` deseni yedek
   ve geçici dosyaları da yakalar.

   | Root | Subdirectory | Pattern | OS | Recursive |
   | --- | --- | --- | --- | --- |
   | WinAppDataRoaming | `Godot/app_userdata/2dgame` | `savegame_slot_1.json` | [Cross-Platform] | Hayır |
   | WinAppDataRoaming | `Godot/app_userdata/2dgame` | `savegame_slot_2.json` | [Cross-Platform] | Hayır |
   | WinAppDataRoaming | `Godot/app_userdata/2dgame` | `savegame_slot_3.json` | [Cross-Platform] | Hayır |

3. **Root Overrides** (her biri yukarıdaki üç satıra uygulanır):

   | Original Root | OS | New Root | Add/Replace Path | Replace Path |
   | --- | --- | --- | --- | --- |
   | WinAppDataRoaming | Linux + SteamOS | LinuxXdgDataHome | `godot/app_userdata/2dgame` | Evet |
   | WinAppDataRoaming | MacOS | MacAppSupport | `Godot/app_userdata/2dgame` | Evet |

4. Kaydet, sonra **Publish** et. Oyun yayımdaysa önce "Enable cloud support for developers only" ile dene.
5. **Dynamic Cloud Sync** (oyun açıkken indirme, ör. Steam Deck uykudan uyanma) **işaretlenmez**.
   Çakışma denetimi yalnızca açılışta çalışır; oyun açıkken diskin altından değişen kayıt denetlenmez.

Proje adı (`config/name`) veya `use_custom_user_dir` değişirse kayıt klasörü de değişir. Bu durumda tablo
ve panel güncellenmeli, eski klasördeki kayıtlar taşınmalıdır.

## Çakışma kuralı: sessiz veri kaybı yok

**Birinci katman, Steam'in kendi çakışma penceresi.** Hem yerel dosya hem bulut, son eşitlemeden sonra
değiştiyse Steam, oyunu başlatmadan önce oyuncuya hangisini kullanacağını sorar.

**İkinci katman, oyunun koruması** (`scripts/components/cloud_save_guard.gd`):

- Steam'in pencereyi göstermediği ya da oyuncunun yanlış seçtiği durumları yakalar. Örnekler: bulutun eski
  bir kaydı geri getirmesi, iki cihazda ayrı ilerleme, başka cihazda silinen yuva.
- Her kayıt bir `save_id` ve öncekilerin kimliklerini (`save_history`, en fazla 20) taşır. Bu alanlar
  bütünlük özetine dahildir.
- `SaveManager` her başarılı kayıttan ve yedekten kurtarmadan sonra yuvanın bir kopyasını
  `user://device/` altına yazar; bu kopya eşitlenmez.
- Açılışta (`SaveManager._ready` → `check_cloud_saves`) her yuva bu kopyayla karşılaştırılır:

| Durum | Anlamı | Ne olur |
| --- | --- | --- |
| `no_device_copy` | Bu cihazda bu yuvaya hiç kayıt yazılmadı (yeni cihaz, ilk açılış) | Buluttaki kayıt sorgusuz kullanılır. |
| `in_sync` | Aynı kayıt | Hiçbir şey. |
| `cloud_newer` | Yuva, bu cihazdaki son kaydın devamı (başka cihazda ilerlendi) | Kabul edilir; cihaz kopyası güncellenir. |
| `cloud_older` | Yuva, bu cihazdaki son kaydın atası (bulut eskiyi geri getirdi) | **Çakışma** |
| `diverged` | İki cihaz aynı kayıttan ayrı ilerledi, ya da bulut dosyası okunamıyor | **Çakışma** |
| `cloud_deleted` | Yuva başka cihazda silindi, bu cihazda kopyası var | **Çakışma** |

Çakışmada hiçbir dosya değiştirilmez. Ana menü açılışında `scripts/ui/cloud_conflict_prompt.gd`, her yuva
için iki sürümü (kayıt zamanı, oynama süresi, bölüm) gösterip oyuncuya sorar:
**Bu Cihazdakini Kullan** / **Buluttakini Kullan**.

- Varsayılan odak bu cihazın sürümündedir.
- Pencere Esc ile kapanmaz; seçim yapılmadan yuvaya dokunulmaz.
- **Seçilmeyen sürüm silinmez**, `user://device/savegame_slot_N_discarded.json` olarak saklanır. Destek
  gerekirse bu dosya yuva dosyasının yerine kopyalanarak geri getirilebilir.
- Oyuncunun kendi yaptığı silme (`SaveManager.delete_save`) cihaz kopyasını da kaldırır; çakışma sayılmaz.

API: `SaveManager.check_cloud_saves()`, `get_cloud_conflicts()`, `resolve_cloud_conflict(slot, keep_device)`.
Koruma, başsız (headless) çalışmada ve ağaca eklenmemiş `SaveManager` örneklerinde kapalıdır
(`cloud_guard_enabled`).

## Cihazlar ve işletim sistemleri arası uyumluluk

- Kayıt JSON'dur, UTF-8'dir ve yalnızca `res://` sahne yolları içerir; mutlak dosya yolu yoktur.
- Bütünlük özeti anahtarları sıralı JSON üzerinden hesaplanır. Satır sonu (CRLF/LF), girinti ve anahtar
  sırası doğrulamayı etkilemez.
- `saved_at_unix` saat diliminden bağımsız kayıt zamanıdır. Görünen `timestamp` cihazın yerel saatidir;
  bu yüzden karar zamana göre değil soy kaydına göre verilir.
- Daha yeni bir oyun sürümünün kaydı (şema > `CURRENT_SCHEMA_VERSION`) eski sürümde yüklenmez ve
  açıklayıcı bir hata verir. Dosya bozulmaz; güncellenen cihazda tekrar açılır.

## Doğrulama

`godot --headless --path . --script res://verify_cloud_saves.gd` komutu 50 kontrol çalıştırır:

- sınıflandırma tablosu;
- her çakışma türünün tespiti ve iki yönde çözümü; seçilmeyen sürümün korunması;
- `SaveManager` ile kayıt → bulut eskiyi geri getirir → tespit → yerel ilerlemenin geri gelmesi;
- Steam olmadan yerel kayıt ve yükleme;
- mutlak yol olmaması, anahtar sırası, CRLF ve girinti değişikliği;
- seçim penceresinin akışı.

Test gerçek yuvalara dokunmaz (`user://verify_cloud/`).

**Elle yapılacak doğrulama (gerçek App ID ve panel ayarı gerektirir):**

1. Steam konsolunda (`steam://open/console`) `testappcloudpaths <AppID>` ve `set_spew_level 4 4` çalıştır.
2. Cihaz A'da bir yuvaya kaydet ve oyunu kapat. Konsolda dosyanın yüklendiğini gör.
3. Cihaz B'de (tercihen başka işletim sistemi) oyunu aç ve aynı yuvadan devam et.
4. Cihaz A çevrimdışıyken ilerle; B'de de ilerle. A'yı çevrimiçi açınca Steam'in ve/veya oyunun çakışma
   penceresinin çıktığını, seçilmeyen sürümün `device/` altında kaldığını gör.
5. Bitince `testappcloudpaths 0` ve `set_spew_level 0 0`.
