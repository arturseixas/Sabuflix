# Sabuflix

App de streaming de cinema cult em Flutter, com catálogo vindo do addon
[Cinemeta](https://v3-cinemeta.strem.io/manifest.json) (protocolo de addons do Stremio).

**Baixar o APK mais recente:**
https://github.com/arturseixas/sabuflix/releases/latest/download/sabuflix.apk

## O que tem

- **Início** — destaque rotativo dos filmes em alta e fileiras de Populares, Aclamados,
  Novidades do ano, Séries e gêneros.
- **Coleção** — catálogo completo com Filmes/Séries, ordenação (Populares, Aclamados, Por ano) e gênero.
- **Buscar** — busca de filmes e séries no Cinemeta.
- **Detalhes** — sinopse, direção e elenco, nota IMDb, temporadas e episódios, trailers e semelhantes.
- **Minha Lista** e "Continuar explorando", salvos no aparelho.
- **Assistir** — player próprio em tela cheia (libmpv, via `media_kit`), com retomada de onde parou.
  Episódios de séries tocam direto da lista.
- **Legendado | Dublado** — alternância salva no aparelho. Legendado toca o áudio original com
  legenda em português (pt-BR); Dublado toca a versão em português e, se não houver, avisa e cai no legendado.
- **Versões** — lista opcional (qualidade, tamanho, áudio) com "Automático" no topo.
- **Downloads** — aba própria. Baixa filmes e episódios em segundo plano (continua com o app
  fechado, com notificação), junto com a legenda em português. A lista de versões para baixar vem
  **do menor arquivo para o maior**, com o tamanho real conferido no servidor; links mortos,
  páginas e streams HLS ficam de fora. O que já foi baixado toca do aparelho, sem internet.
- **Atualização dentro do app** — ao abrir (e ao voltar para) o app, ele consulta a última release
  no GitHub. Se houver build mais nova, mostra o que mudou (a mensagem do commit) e o botão
  "Atualizar", que baixa o APK com notificação e abre o instalador do Android. "Depois" silencia
  aquela build por 12 h. No fim da aba Downloads ficam a versão atual e "Procurar atualização".
  O número da build vem do workflow (`--dart-define=BUILD_NUMBER`); compilado à mão, não procura.
- **Transmitir para a TV** — ícone de transmitir no topo da página do título e no player (passa do
  ponto em que está). Acha as TVs da rede sozinho e funciona com quatro tipos:

  | TV | Protocolo | Legenda | Começa de onde parou | Avançar |
  |---|---|---|---|---|
  | Roku | ECP ("Play on Roku", porta 8060) — só MP4 e HLS | não | não | voltar 10 s |
  | Google TV / Chromecast | Google Cast (CASTV2, porta 8009) | sim (WebVTT) | sim | sim |
  | Samsung, LG e outras | DLNA / UPnP AVTransport | sim (SRT) | sim | sim |

  A escolha de fonte considera o que cada TV toca (`StreamSource.tvAdjustment`): evita arquivo com
  hindi + original (a TV tocaria o hindi), MKV/HEVC/DTS no Google TV e HLS por DLNA. Quando a fonte
  exige cabeçalhos — e sempre no DLNA — o vídeo passa por uma ponte no celular (`CastRelay`,
  servidor HTTP local com Range, HLS reescrito e legenda); aí o app precisa ficar aberto. Se a TV
  não conseguir tocar uma fonte, a próxima entra sozinha. O celular vira controle remoto, e uma
  barrinha "Na TV" fica acima da navegação.

  Roku: Configurações > Sistema > Configurações avançadas do sistema > Controle por aplicativos
  móveis > Acesso à rede: Padrão.
- **Para você** — recomendação híbrida (`lib/data/recommend.dart`), com as fileiras "Continuar
  assistindo", "Para você", "Porque você viu X" e "Quem viu X também viu", "Gostei / Não é pra mim"
  na página do título e "Semelhantes" pelo mesmo algoritmo:
  1. **Sinais de gosto** por título: terminou 3 · assistiu 20%+ 2 · começou 0,6 · largou no começo
     −0,5 · gostei 3,5 · não é pra mim −4 · Minha Lista 1,5 · baixou 2 · abriu a página 0,3. Séries
     com vários episódios pesam mais; sinais antigos perdem força (meia-vida de 90 dias, mínimo 35%).
  2. **Perfil de gosto**: soma ponderada das características de cada título — gêneros, década,
     tipo e, pelos detalhes, direção (peso maior: cinema de autor), elenco e país.
  3. **Candidatos**: catálogos dos gêneros preferidos (populares e aclamados), títulos parecidos com
     o último curtido e a filtragem colaborativa do Supabase.
  4. **Nota** = semelhança com o gosto (cosseno) + qualidade (nota IMDb) + força colaborativa; fica
     de fora o que já viu, está vendo, não curtiu ou já está na lista.
  5. **Variedade** (MMR): a fileira não enfileira tudo do mesmo gênero.
- **Conta** (Supabase Auth, e-mail e senha) — opcional: sem conta tudo funciona no aparelho. Com conta,
  Minha Lista, histórico, avaliações e Legendado/Dublado sincronizam entre aparelhos (local primeiro;
  ao entrar, junta os dois lados), e a recomendação ganha o colaborativo. Sair limpa o aparelho;
  "Excluir conta" apaga tudo na nuvem.
- Trailers continuam abrindo no app do YouTube.

## Fontes (addons do Stremio)

O app fala o protocolo de addons do Stremio, mas esconde as fontes: o usuário só aperta "Assistir".

| Papel | Addon | Endpoint |
|---|---|---|
| Catálogo e metadados | Cinemeta | `/catalog`, `/meta` |
| Áudio original | HdHub | `/stream/{type}/{id}.json` |
| Áudio original | PenguPlay | `/stream/{type}/{id}.json` (+ legendas) |
| Áudio original | PlavioHD | `/stream/{type}/{id}.json` (+ legendas) |
| Áudio original | Nuvibox | `/stream/{type}/{id}.json` |
| Domínio público | Archive.org (extras como trailers filtrados) | `/stream/movie/{id}.json` |
| Dublado (pt-BR) | FrostStream | `/stream/{type}/{id}.json` |
| Legendas | OpenSubtitles PRO (pt-BR, pt-PT, inglês; sem IA), PenguPlay e PlavioHD de reserva | `/subtitles/{type}/{id}.json` |

As URLs ficam em `lib/data/addons.dart` (`Addon.defaults`).

### Leitor de fontes (`SourceRace`, em `lib/data/playback.dart`)

Não trabalha em etapas ("busca tudo → ordena → testa → toca"): é uma corrida contínua.

- **Antes do clique.** Ao abrir o app, as conexões com os addons já são abertas (e ficam vivas
  por 2 min). Ao encostar o dedo num pôster, abrir a página de um título ou ver um destaque por
  2 s, o plano de reprodução é montado e guardado por 4 min: o "Assistir" só abre o vídeo.
- **Lista no aparelho.** As respostas dos addons ficam salvas (até 6 h para fontes). Reabrindo o
  app, as fontes conhecidas entram na corrida antes de qualquer rede; as novas chegam por cima.
- **Cada resposta entra na hora.** Cada addon que responde vira candidatas, e as 6 melhores são
  testadas na hora (pedido de 2 bytes), mantendo até 12 testes em andamento. Link expirado ou
  removido sai em ~0,3 s e o próximo entra.
- **Decide assim que dá.** Uma fonte boa (1080p leve, áudio certo) que respondeu: decide na hora,
  sem esperar addon lento. Só medianas: espera até ~1,8 s por uma melhor. Servidor que demora a
  responder perde pontos (demora = buffer). Sem nada confirmado em 7 s, decide pela nota e segue
  testando por trás.
- **Depois da decisão.** O que chega atrasado vira reserva no mesmo plano, e as legendas também.
  Se a fonte falhar, o player pula direto para a próxima já confirmada, do mesmo ponto.

Medido aqui com os addons reais (filme): ~1,2 s a frio e ~0,4 s com o app reaberto.

## Estrutura

```
lib/
  cast/      transmitir: descoberta (SSDP/mDNS), Roku, Google Cast, DLNA, ponte, sessão
  core/      tema (cores e tipografia), tradução de gêneros
  data/      cliente Cinemeta, addons de fontes/legendas, escolha automática, Minha Lista,
             recomendação, conta e sincronização (Supabase)
  screens/   Início, Coleção, Buscar, Minha Lista, Detalhes, Player, navegação
  widgets/   componentes (botões, capas, fileiras, Legendado/Dublado, versões)
test/        testes com respostas simuladas (Cinemeta e addons de fontes)
```

## Desenvolvimento

```bash
flutter pub get
flutter analyze && flutter test
flutter run                 # celular conectado ou emulador
flutter build apk --release # gera build/app/outputs/flutter-apk/app-release.apk
```

O workflow `.github/workflows/apk.yml` compila e publica o APK em **Releases** a cada push.

## Supabase

Esquema em `supabase/migrations/` (tabelas `profiles`, `my_list`, `watch_progress`, `ratings`, com RLS:
cada pessoa só vê o que é seu). Funções:

- `also_watched(meta_id)` — "quem viu X também viu": títulos que os fãs de X também curtem,
  normalizado pela popularidade (tipo cosseno). Só devolve títulos com 2+ pessoas em comum.
- `recommend_for_me()` — filtragem colaborativa item a item para quem está logado.
- `delete_my_account()` — a pessoa apaga a própria conta.

Para validar sem o Supabase: `psql -f supabase/tests/supabase_shim.sql -f supabase/migrations/*.sql
-f supabase/tests/check.sql` num PostgreSQL comum.

## Assinatura

Os APKs do protótipo são assinados com `android/app/sabuflix-dev.jks` (senha `sabuflix-dev`),
que fica no repositório para que cada build nova instale por cima da anterior.
**Antes de distribuir publicamente**, gere uma chave de produção e crie `android/key.properties`
(fica fora do git):

```properties
storeFile=/caminho/para/sabuflix-release.jks
storePassword=...
keyAlias=...
keyPassword=...
```
