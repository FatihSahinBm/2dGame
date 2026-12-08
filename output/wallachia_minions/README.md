# Eflak minyon sprite kaynakları (2D-142)

Ghoul ve Kalkanlı Muhafız'ın ham üretim sayfaları. Oyuna giren kareler
`2-dgame/assets/characters/{ghoul,shield_guard}/` altındadır ve bu sayfalardan üretilir.

## Nasıl üretildi

- Araç: Higgsfield üzerinden GPT Image 2.6, 1k çözünürlük, şeffaf arka plan (taş devri minyonlarıyla aynı hat).
- Her karakter için önce `reference.png` (kalite: high) üretildi. Stil referansı olarak oyunun kendi
  karakterleri verildi: `vlad_all_animations/master_references/01_vlad_normal_master.png`,
  `03_vlad_werewolf_master.png` ve `necromancer_all_animations/master_references/necromancer_master_cutout.png`.
- Her animasyon, o `reference.png` referans verilerek tek sayfa (`<animasyon>_raw.png`, kalite: medium)
  olarak üretildi: 4 kare için 2x2, 6 kare için 3x2 ızgara, sağa bakan yan görünüş, kareler arasında
  boşluk, efektsiz (iz, toz, kan, gölge yok).
- Harcama: 2 referans + 11 sayfa = 13,5 kredi. Bir sayfa (muhafız idle) ilk denemede üretim hatası
  verdi ve yeniden gönderildi.

## Tasarım dili

Vlad ordusuna ait görünmeleri için: koyu, yüksek detaylı boyalı piksel sanatı, 1 piksellik koyu dış çizgi,
soluk toprak tonları ve tek vurgu rengi olarak kan kırmızısı. Ghoul: kemik rengi ten, yırtık kefen, kopuk
pranga. Muhafız: kararmış çelik zırh, kürk yaka, kızıl pelerin, ejder armalı kule kalkanı ve kısa mızrak.

## Oyun karelerini yeniden üretmek

`2-dgame/` klasöründe (Python 3.13, Pillow ve numpy gerekir):

    py -3.13 tools/build_minion_sprites.py tools/minion_sprites/ghoul.json
    py -3.13 tools/build_minion_sprites.py tools/minion_sprites/shield_guard.json

Boyut (`target_height`), kare hızı (`fps`) ve palet (`colors`) bu JSON dosyalarından değişir; yeniden görsel
üretmek gerekmez. Muhafızın saldırı sayfasında iki kare birbirine 2 piksel kadar yaklaştığı için o
animasyonda `"min_gap": 1` kullanılır (araca bu görev için eklendi). Önizlemeler `<karakter>/preview/` altına çıkar.

Kodeks portreleri (`assets/ui/portraits/portrait_{ghoul,shield_guard}.png`) `reference.png` dosyalarının
128x128 çerçeveye küçültülmüş hâlidir.

## Oyun içi boyutlar

| Karakter | Yükseklik | Hücre | Hizalama |
|---|---|---|---|
| Ghoul | 50 px | 86x65 | zemin (atılma karelerinde havada) |
| Kalkanlı Muhafız | 66 px | 90x74 | zemin |

`ingame_ghoul.png` ve `ingame_shield_guard.png` zindan bölümündeki görünümü gösterir
(`tools/capture_wallachia_minions.gd` ile alınır).
