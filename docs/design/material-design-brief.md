# Contextera — Color System & Material Design

Contextera'nın görsel kimliğini doğadaki fiziksel ve optik fenomenlerden ilham alan, rafine, sakin ve kendine özgü bir tasarım sistemi üzerine kurmak istiyorum.

Temel tasarım felsefesi:

**Color as a consequence of material, rather than decoration.**

Renkleri yalnızca dekoratif öğeler olarak değil, fiziksel bir materyalin ışıkla etkileşiminin sonucu olarak ele al.

## 1. Genel tasarım mimarisi

Design System iki bağımsız katmandan oluşmalı:

- **Core Color System:** Uygulamanın genel renk sistemi ve semantic design token'ları.
- **Material Library:** Fiziksel fenomenlerden ilham alan, prosedürel olarak üretilen özel UI materyalleri.

Core Color System tamamen Iridescent materyalinin kromatik karakterinden türetilecek.

Material Library içerisinde üç materyal bulunacak:

- IridescentMaterial — Signature Material
- VerdantLivingMaterial — Special-purpose Material
- MoltenGlassMaterial — Special-purpose Material

Glacial Crystal kapsam dışıdır.

Verdant ve Molten, primary/secondary/tertiary renk hiyerarşisinin parçası değildir. Bunlar genel kromatik bütünlüğün içerisinde bilinçli olarak oluşturulan yerel istisnalardır.

## 2. Thin-Film Iridescence — Identity

Uygulamanın temel görsel kimliği ve genel renk sisteminin kaynağıdır.

Fiziksel referans: Asfalt üzerine dökülmüş ince yağ veya mazot tabakasının oluşturduğu gökkuşağımsı ışık girişimi.

### Referans renk paleti

- #454961
- #656B91
- #7869A5
- #A39AC8
- #839EAE
- #A4B9A5
- #D0CDA5
- #D0C8D6

### Görsel karakter

- Düşük doygunluklu, metalik ve pastel renkler.
- Organik, akışkan ve düzensiz renk katmanları.
- Mor, lavanta, soluk mavi, gümüş ve soluk yeşil geçişleri.
- Yer yer yoğunlaşan ve kaybolan optik renk kırınımları.
- Nötr ve griye yakın temel yüzeyler.
- Fiziksel malzeme hissi.

### Kullanım alanları

Bu materyalin renk karakteri uygulamanın genelinde kullanılabilir:

- Primary, secondary ve accent renk token'ları.
- Neutral, surface, text ve border renkleri.
- Navigasyon ve genel arayüz elemanları.
- Seçili ve odaklanmış bileşenler.

Ancak gerçek prosedürel shader efekti daha sınırlı kullanılmalıdır:

- Özel kenarlıklar.
- Karakteristik etkileşim noktaları.
- Seçili bileşenlerin kontrollü vurguları.
- Marka kimliğine ait özel görsel öğeler.

Uygulamanın genelinde sürekli gökkuşağı efekti istemiyorum. Arayüz ağırlıklı olarak nötr, sade ve düşük doygunluklu olmalı.

### Teknik yaklaşım

- Thin-film interference
- Fractional Brownian Motion
- Domain warping
- Spatially varying film thickness
- Specular reflection
- Procedural noise
- Subtle micro grain

Başlangıç görsel parametreleri:

- Saturation: 0.70
- Domain warp strength: 2.9
- Color band frequency: 4.1
- Metallic intensity: 0.55

Bunlar göreceli görsel referanslardır.

## 3. Verdant Living — Reassurance

Genel renk sisteminden bağımsız, doğal, otsu, sakin ve dinlendirici bir materyal.

Fiziksel referans: Taze otlar, yosunlar, eğrelti otları ve doğal güneş ışığının içinden geçtiği yapraklar.

### Referans renk paleti

- #253B24
- #405638
- #586F43
- #748B50
- #91A96B
- #B1C28A
- #CED9AE
- #E3E9CF

### Görsel karakter

- Doğal, sıcak ve düşük doygunluklu otsu yeşiller.
- Adaçayı, yosun ve taze yaprak tonları.
- Yumuşak, difüz ışık dağılımı.
- Mat, kadifemsi ve organik yüzey.
- İnce mikro doku.
- Hafif yarı saydamlık ve doğal ışık saçılımı.

Neon yeşil, plastik görünüm, yoğun zümrüt yeşili ve metalik parlaklıktan kaçın.

### Kullanım felsefesi

Verdant kullanıcının dikkatini çekmekten ziyade, kullanıcıya iç rahatlığı veren küçük geri bildirimlerde kullanılmalı.

Bir belirsizliğin ortadan kalktığı, bir şeyin güvenli biçimde sonuçlandığı veya muhafaza edildiği hissini taşımalı.

Potansiyel kullanım alanları:

- Kaydetme ve otomatik kaydetme bilgilendirmeleri.
- Olumlu mikro bildirimler.
- Başarıyla uygulanan değişikliklerin geçici doğrulama efektleri.
- Güven ve tutarlılık göstergeleri.
- Tamamlanma anlarına ait kısa süreli görsel geçişler.

Verdant'ı genel bir başarı rengine indirgeme. Her check ikonu veya başarılı işlem Verdant olmak zorunda değildir.

Navigasyon, genel butonlar, büyük arka planlar, kategori renkleri ve kalıcı selected state'lerde kullanma.

### Teknik yaklaşım

- Chlorophyll-inspired spectral absorption
- Subsurface scattering approximation
- Diffuse reflection
- Soft domain warping
- Multi-scale organic noise
- Spatially varying pigment density
- Subtle cellular microstructure
- Matte surface shading

Gerçek bitki desenleri oluşturma. Bitkilerin fiziksel ve optik karakterini soyutla.

## 4. Molten Glass — Intensity

Çok nadir ve kontrollü biçimde kullanılacak, sıcak ve içsel ışıldama karakterine sahip özel materyal.

Fiziksel referans: Yüksek sıcaklıkta şekillendirilen erimiş cam.

### Referans renk paleti

- #651507
- #B92D06
- #F45108
- #FF8700
- #FFBD00
- #FFE52E
- #FFF77A
- #FFFBC8

### Görsel karakter

- Koyu kızıldan sıcak amber ve açık sarıya uzanan renkler.
- Materyalin kendi içerisinden ışık yayıyormuş hissi.
- Viskozite, yoğunluk ve fiziksel derinlik.
- Kontrollü içsel ışıldama.
- İnce camsı yansımalar.
- Ağır ve akışkan materyal karakteri.

Sıradan bir turuncu gradient, alev efekti veya dışarıdan uygulanmış yoğun glow istemiyorum.

### Kullanım felsefesi

Molten kalıcı bir arayüz kimliğinden ziyade belirli bir anın, oluşumun veya etkileşimin karakterini ifade etmeli.

Potansiyel kullanım alanları:

- Özel etkileşim noktaları.
- Anlık ve geçici vurgular.
- İçeriklerin veya yapıların oluşturulma anları.
- Dönüşüm ve değişim efektleri.
- Aktif işlemlere ait küçük göstergeler.
- Kendine özgü karakter taşıması istenen istisnai bileşenler.
- Mikro animasyonlar ve ince kenarlık efektleri.

Büyük turuncu yüzeylerden, sürekli animasyondan ve yoğun bloom efektlerinden kaçın.

### Teknik yaklaşım

- Blackbody-inspired thermal emission
- Internal volumetric glow approximation
- Spatially varying temperature field
- Procedural fluid noise
- Domain warping
- Fresnel reflection
- Specular highlights
- Controlled bloom
- Translucency approximation

## 5. Materyaller arasındaki ilişki

Materyaller birbirleriyle görsel rekabete girmemeli.

- Iridescent — Identity: Uygulamanın kendisini ifade etmesi.
- Molten — Intensity: Bir şeyin gerçekleştiğini hissettirmesi.
- Verdant — Reassurance: Her şeyin yolunda olduğunu hissettirmesi.

Uygun kullanım alanlarında materyaller arasında geçişler de tasarlanabilir.

Örneğin bir oluşum veya değişim anında Molten ortaya çıkabilir, güvenli biçimde tamamlandığında kısa süreli Verdant karakterine geçebilir ve ardından arayüz tekrar nötr Iridescent kimliğine dönebilir.

Bu örnekleri zorunlu fonksiyonel eşleştirmeler olarak değerlendirme. Materyallerin kesin kullanım yerleri daha sonra belirlenecek.

## 6. Teknik mimari

Mevcut SwiftUI/macOS proje mimarisini incele.

Materyalleri mümkün olduğunca native Metal Shading Language kullanarak prosedürel biçimde üret. Deployment target destekliyorsa SwiftUI ShaderLibrary, colorEffect, layerEffect ve gerektiğinde distortionEffect API'lerinden yararlan.

Önerilen organizasyon:

```
DesignSystem/
├── Tokens/
│   └── Colors/
├── Materials/
│   ├── Iridescent/
│   ├── VerdantLiving/
│   └── MoltenGlass/
├── Shaders/
│   ├── Common/
│   ├── ThinFilmIridescence.metal
│   ├── VerdantLiving.metal
│   └── MoltenGlass.metal
├── Modifiers/
└── Previews/
    └── MaterialPlayground/
```

Bu yapıyı mevcut codebase'in mimarisine adapte et. Gereksiz refactoring yapma.

Ortak noise, domain warping, lighting ve yardımcı matematik fonksiyonlarını yeniden kullan. Ancak farklı fiziksel fenomenleri aynı renklendirme algoritmasına indirgeme.

Her materyal:

- Bağımsız ve tekrar kullanılabilir olmalı.
- Parametrik olarak kontrol edilebilmeli.
- Fill, stroke, border, background ve overlay olarak uygulanabilmeli.
- Light Mode ve Dark Mode ile uyumlu olmalı.
- Varsayılan olarak statik çalışmalı.
- Opsiyonel ve kontrollü animasyonları desteklemeli.
- Reduce Motion tercihine saygı göstermeli.
- GPU performansı açısından optimize edilmeli.
- Statik kullanımda gereksiz sürekli render oluşturmamalı.

Core Color System, shader implementasyonlarından bağımsız olmalı.

## 7. Material Playground

Materyalleri mevcut uygulama ekranlarına yaymadan önce bağımsız bir Material Playground oluştur.

Bu ortam içerisinde:

- Üç materyalin görsel örnekleri.
- Renk paletleri.
- İnteraktif shader parametreleri.
- Farklı boyut ve şekillerde materyal yüzeyleri.
- Border, fill, icon, indicator, button ve overlay örnekleri.
- Mikro etkileşim örnekleri.
- Materyaller arasındaki geçişler.
- Light Mode ve Dark Mode karşılaştırmaları.

bulunmalı.

Özellikle küçük ölçekte kullanımda materyallerin optik karakterlerini koruyup koruyamadıklarını değerlendir.

## 8. Genel tasarım prensipleri

- Unified chromatic identity.
- Neutral-first design.
- Iridescent-derived color system.
- Independent material library.
- Physically inspired optical effects.
- Restrained material expression.
- Low visual noise.
- Native macOS aesthetic.
- High readability.
- Subtle interaction feedback.

Uygulama renkli ve efektlerle dolu bir arayüz gibi değil, sakin ve rafine bir arayüz içerisinde fiziksel materyallerin yer yer kendilerini gösterdiği bir deneyim gibi hissettirmeli.

**Quiet surfaces, expressive materials.**

**One chromatic identity, multiple material expressions.**

Önce mevcut codebase'i incele, ardından Design System ve Material Playground seviyesinde implementasyonu gerçekleştir. Materyallerin kesin kullanım konumlarını henüz belirleme ve mevcut uygulama ekranlarının tasarımını değiştirme.