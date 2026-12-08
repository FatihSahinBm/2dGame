# 2D-151 — Mermi ve Efektler İçin Nesne Havuzlama: Ölçüm ve Karar

**Karar: Havuz eklenmedi.** Mevcut "oluştur, işi bitince sil" yöntemi korunuyor.

Görev, havuzun yalnızca *ölçümle doğrulanmış bir performans sorunu varsa* eklenmesini istiyor.
Ölçümde böyle bir sorun çıkmadı: gerçekçi en yoğun çatışmada kare süresi havuzlu ve havuzsuz aynı.

## Nasıl ölçüldü

Araç: `tools/bench_spawn_pooling.gd` (oyun koduna dokunmaz, gerçek sahneleri ve `CombatVfx`'i kullanır).

```powershell
# 2-dgame/ içinden
& $g --path . --script res://tools/bench_spawn_pooling.gd              # pencereli: gerçek kare süresi
& $g --headless --path . --script res://tools/bench_spawn_pooling.gd   # yalnızca işlemci maliyeti
```

- **Makine:** Intel i7-12700H, RTX 3050 Laptop, 144 Hz ekran, Godot 4.7.2, 2026-12-08.
- **Tekil maliyet:** her tür 1000 kez oluşturulup silindi; karşısına havuzun en ucuz biçimi
  (düğüm sahnede kalır, gizlenir, alınınca durumu sıfırlanır) kondu.
- **Senaryo:** 6 saniyelik çatışma, bir ısınma turundan sonra iki tekrar.
  - *Gerçekçi tepe* (saniyede 51 üretim): 12 atıcı düşmanın 2 saniyede bir atışı (6 mermi),
    oyuncunun saniyede ~3 vuruşunun 5 hedefe iki hasar taraması (30 hasar etiketi), 15 vuruş kıvılcımı.
    Oyundaki düşmanların atış aralığı 1,8–2,2 sn; bu yük bilinen sahnelerin üstünde.
  - *Stres* (saniyede ~424 üretim): yukarıdakinin 10 katı. Oyunda bu yoğunluk yok.

## Sonuçlar

### Tekil maliyet (pencereli, mikro saniye)

| Tür | Oluştur | Sil | Havuzdan al + geri ver | Üretim başına kazanç |
| --- | ---: | ---: | ---: | ---: |
| Siber enerji mermisi | 80,5 | 13,8 | 6,0 | 88,3 |
| Kara büyü mermisi | 22,3 | 8,8 | 5,6 | 25,5 |
| Alevli ok | 89,6 | 17,7 | 6,6 | 100,7 |
| Fırlatılan bıçak | 87,6 | 19,0 | 7,3 | 99,3 |
| Fırlatılan meşale | 99,2 | 19,9 | 7,3 | 111,8 |
| Fırlatılan kutsal su | 102,8 | 20,6 | 7,0 | 116,4 |
| Vlad mızrağı | 92,5 | 12,1 | 5,1 | 99,5 |
| Hasar etiketi | 50,1 | 5,2 | 5,4 | 49,9 |
| Vuruş kıvılcımı | 50,8 | 4,4 | 2,6 | 52,6 |

Bir üretim en fazla ~0,12 ms tutuyor; 60 kare/sn bütçesi 16,7 ms.

### Çatışma senaryosu (pencereli, iki tekrar)

| Yük | Yöntem | Üretim maliyeti (ms/sn) | Bir çekirdeğin payı | Kare ort. (ms) | Kare p99 (ms) | Kare en uzun (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Gerçekçi tepe | havuzsuz | 18,8 / 22,5 | %1,9 / %2,2 | 6,95 / 6,95 | 8,1 / 8,9 | 8,9 / 11,2 |
| Gerçekçi tepe | havuzlu | 14,4 / 11,5 | %1,4 / %1,1 | 6,94 / 6,95 | 8,5 / 8,4 | 10,8 / 9,5 |
| Stres 10× | havuzsuz | 129,2 / 111,8 | %12,9 / %11,2 | 6,97 / 6,95 | 11,9 / 10,4 | 17,5 / 13,7 |
| Stres 10× | havuzlu | 51,0 / 39,5 | %5,1 / %4,0 | 6,94 / 6,95 | 9,1 / 8,4 | 11,5 / 9,8 |

Headless tekrarında (iki tekrar) gerçekçi tepe maliyeti havuzsuz 17,5 / 13,5, havuzlu 12,6 / 6,5 ms/sn;
stres 10× havuzsuz 88,7 / 71,3, havuzlu 32,6 / 36,6 ms/sn. Aynı tablo: fark var ama küçük.

## Yorum

- **Gerçekçi tepe yükte sorun yok.** Ortalama kare süresi iki yöntemde aynı (6,95 ms, 144 kare/sn
  korunuyor). En yavaş %1'lik kareler 8–9 ms; 60 kare/sn bütçesinin (16,7 ms) yarısı. p99 ve en uzun
  kare farkı tekrarlar arasında yön değiştiriyor, yani ölçüm gürültüsü içinde.
- **Havuzun kazancı ölçülebiliyor ama küçük.** Üretim maliyeti saniyede 4–11 ms düşüyor; bu bir
  çekirdeğin %0,5–1'i, kare başına 0,1–0,2 ms.
- **Fark ancak 10 kat streste anlam kazanıyor.** Orada havuz p99'u ~2–3 ms, en uzun kareyi ~4–6 ms
  indiriyor. Havuzsuz hâlde en uzun kare bir tekrarda 17,5 ms (16,7 ms'nin hemen üstü), diğerinde 13,7 ms.
- **Godot'ta çöp toplayıcı duraklaması yok.** Havuzlamanın başka motorlardaki asıl gerekçesi burada
  geçerli değil; silme maliyeti üretim başına 5–20 µs.

## Havuz eklenseydi neye mal olurdu

Ölçüm aracındaki havuz taslağı yazılırken görülen, gerçek bir havuzun çözmek zorunda olduğu noktalar:

- Mermiler ömürlerini `_ready` içinde açılan zamanlayıcıyla veya `await` ile bitirip kendini siliyor
  (`cyber_energy_projectile`, `dark_magic_projectile`). Havuzda bu zamanlayıcı bir sonraki kullanımda
  ateşlenip canlı mermiyi patlatır.
- Hasar etiketi ve kıvılcım kendini tween/zamanlayıcı ile siliyor (`CombatVfx`); havuz için yaşam
  döngüsünün yeniden yazılması gerekir.
- Mermiler `reflectable_projectile` grubunda; oyuncunun savuşturma taraması grubu geziyor. Havuzda
  bekleyen mermi gruptan çıkarılmazsa savuşturulabilir.
- Yansıtılan mermi hızını, hasarını, rengini ve çarpışma maskesini değiştiriyor; hepsinin sıfırlanması gerekir.
- Beş mermi betiği (yedi sahne), etiket ve kıvılcım üreticileri ile onları çağıran dokuz betik değişir.

Yani kare başına 0,1–0,2 ms için, "önceki kullanımdan durum taşıma" türünde hata riski alınır.

## Ne zaman yeniden bakılmalı

Aşağıdakilerden biri olursa aracı tekrar çalıştırın:

- Sürekli üretim saniyede ~200'ü aşan bir tasarım (mermi yağmuru atan boss, sürü dalgası) eklenirse.
- Hedef donanım belirgin biçimde zayıflarsa (ör. Steam Deck) ve p99 kare süresi 16,7 ms'ye yaklaşırsa.
- Oyun içi profilde üretim/silme, kare süresinin %5'inden fazlasını tutarsa.

O durumda en çok kazandıran sıra: fırlatılabilirler ve oklar (üretim başına ~100 µs), sonra hasar
etiketi (sayıca en çok üretilen).
