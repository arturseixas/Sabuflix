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
- Trailers continuam abrindo no app do YouTube.

## Fontes (addons do Stremio)

O app fala o protocolo de addons do Stremio, mas esconde as fontes: o usuário só aperta "Assistir".

| Papel | Addon | Endpoint |
|---|---|---|
| Catálogo e metadados | Cinemeta | `/catalog`, `/meta` |
| Áudio original | HdHub | `/stream/{type}/{id}.json` |
| Áudio original | PenguPlay | `/stream/{type}/{id}.json` (+ legendas) |
| Dublado (pt-BR) | FrostStream | `/stream/{type}/{id}.json` |
| Legendas | OpenSubtitles v3, PenguPlay | `/subtitles/{type}/{id}.json` |

As URLs ficam em `lib/data/addons.dart` (`Addon.defaults`). Como a escolha funciona:

1. Busca as fontes de todos os addons em paralelo (já ao abrir a página do título). Não espera o
   mais lento: depois de ~8 s, se já há fontes, segue com elas; o resto entra no cache.
2. Descarta o que não toca direto: torrents, links externos, avisos e doações.
3. Ordena por nota (`StreamSource.score`): 1080p leve primeiro, 4K enorme, remux,
   "download only" e taxa de bits alta no fim; áudio coerente com Legendado/Dublado. Dublagens
   estrangeiras ("Russian dub") e legendas gravadas na imagem ("Arabic sub audio") vão para o fim.
4. Testa as melhores em paralelo pedindo 1 byte (pega links expirados, removidos ou páginas HTML)
   e toca a primeira que responder.
5. Se a fonte não abrir em ~20 s, der erro ou travar carregando, o player passa sozinho para a
   próxima, do mesmo ponto.
6. Escolhe a faixa de áudio (original ou português) e a legenda (pt-BR do arquivo, senão do
   OpenSubtitles, senão inglês). Tudo pode ser trocado no player.

## Estrutura

```
lib/
  core/      tema (cores e tipografia), tradução de gêneros
  data/      cliente Cinemeta, addons de fontes/legendas, escolha automática, Minha Lista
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
