
CapVault (CAPV) — Pregled projekta, ideja, cilj i mehanika

1. Ideja, cilj i namena koina

• Osnovna ideja: CapVault (CAPV) je nastao sa ciljem da spoji dve stvari koje u kripto svetu retko idu zajedno — strogu oskudnost nalik Bitkoinu (fiksni maksimum od 1.000.000 CAPV, deljiv na 18 decimala) i 100% realno pokriće u američkom dolaru (USDC) sa automatskim generisanjem kamate.
• Cilj projekta: Stvoriti potpuno transparentan, ne-kastodi (non-custodial) i nezaustavljiv (unstoppable) finansijski protokol u kojem nijedan centralni administrator ne može da štampa nove tokene, zamrzne sredstva ili ukrade trezor, a vrednost tokena ima matematički garantovan donji prag (price floor).
• Namena koina (CAPV):
	1. Dugoročna digitalna štednja sa pokrićem: Zamena za klasičnu oročenu štednju — svaki CAPV token predstavlja direktan vlasnički udeo u USDC trezoru koji automatski zarađuje prinos putem Aave V3 protokola.
	2. A-vista likvidnost u svakom trenutku: Za razliku od klasičnih fondova gde je novac zaključan mesecima, korisnik može u bilo kojoj sekundi da spali svoje tokene putem funkcije redeem() i odmah povuče svoj srazmerni deo USDC-a (umanjen samo za 1% izlazne naknade koja ostaje u trezoru i direktno uvećava vrednost za preostale dugoročne vlasnike).
	3. Pasivni novčani tok u Fazi 2: Kada se dostigne maksimalna ponuda od 1.000.000 CAPV, emitovanje novih tokena se trajno zatvara, a sav budući višak prinosa isplaćuje se vlasnicima direktno u čistom USDC-u (claimUsdcDividend()).

2. Šta je tehnički postignuto i dokazano

• Autonomni Aave V3 Yield Adapter: Svaki uplaćeni USDC se istog trenutka polaže u Aave V3 lending pool (aBasUSDC), gde automatski generiše tržišni prinos bez potrebe za bilo kakvim ručnim uplatama ili intervencijom osnivača.
• Termostat likvidne rezerve (Liquidity Thermostat): Sistem pre svake raspodele proverava slobodan višak iznad osnovne glavnice i rezervisanih dividendi (getLiquidBuffer()). Ako je višak ispod sigurnosnog praga od 2%, isplata kamate se automatski pauzira na 0% kako bi glavnica bila 100% zaštićena u svim tržišnim ciklusima (FED podizanje/spuštanje kamata, VIX panika, recesija).
• Stohastičke epohe i nezaustavljiv rad (Unstoppable Fallback): Vreme je podeljeno na 30-dnevne epohe sa Commit-Reveal kriptografskom zaštitom od manipulacije. Ukoliko osnivač ikada izgubi privatni ključ ili zakasni više od 7 dana, javna funkcija fallbackRollEpoch() omogućava bilo kom korisniku na mreži da nastavi rad protokola zauvek.
• Potpuna zaštita trezora i pravedna raspodela: Osnivaču pripada transparentnih 1.000 CAPV (0,1%) pri kreiranju ugovora, dok 99,9% pripada korisnicima. Funkcija rescueERC20() strogo zabranjuje povlačenje USDC i aUSDC trezora čak i vlasniku ugovora.
• Revizorski nivo testiranja (37/37 testova + 128.000 Invariant poziva): Ugovor je prošao kroz 13 test paketa (uključujući 128.000 haotičnih Stateful Invariant transakcija, simulaciju skale od 10 miliona korisnika i 36-mesečnu složenu kamatu) sa 100,00% pokrivenošću izvršnih naredbi (Statement Coverage).
