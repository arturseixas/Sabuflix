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
- "Assistir" abre o trailer no app do YouTube. O catálogo inclui apenas metadados.

## Estrutura

```
lib/
  core/      tema (cores e tipografia), tradução de gêneros
  data/      catálogo, modelos, Minha Lista
  screens/   Início, Coleção, Buscar, Minha Lista, Detalhes, navegação
  widgets/   componentes (botões, capas, fileiras)
test/        testes do catálogo com respostas simuladas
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
