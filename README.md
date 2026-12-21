# Sabuflix

App de streaming de cinema cult em Flutter.

**Baixar o APK mais recente:**
https://github.com/arturseixas/sabuflix/releases/latest/download/sabuflix.apk

## O que tem

- **Início** — destaque rotativo dos filmes em alta e fileiras de Populares, Aclamados,
  Novidades do ano, Séries e gêneros.
- **Coleção** — catálogo completo com Filmes/Séries, ordenação (Populares, Aclamados, Por ano) e gênero.
- **Buscar** — busca de filmes e séries.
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

  O app escolhe uma versão compatível com a TV. Em alguns casos, como na transmissão
  por DLNA, o vídeo passa pelo celular e o app precisa ficar aberto. O celular funciona
  como controle remoto pela barra "Na TV", acima da navegação.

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

## Estrutura

```
lib/
  cast/      transmitir: descoberta (SSDP/mDNS), Roku, Google Cast, DLNA, ponte, sessão
  core/      tema (cores e tipografia), tradução de gêneros
  data/      catálogo, legendas, reprodução, Minha Lista,
             recomendação, conta e sincronização (Supabase)
  screens/   Início, Coleção, Buscar, Minha Lista, Detalhes, Player, navegação
  widgets/   componentes (botões, capas, fileiras, Legendado/Dublado, versões)
test/        testes com respostas simuladas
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
