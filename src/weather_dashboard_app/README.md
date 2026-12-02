# Weather Dashboard App

App Flutter minimalista que lê o Firebase Realtime Database da Weather Station e:

- plota as últimas 200 leituras de temperatura (vermelho) e umidade (azul), atualizando em tempo real;
- mostra e altera o campo `t_registro` (intervalo entre leituras, em segundos) do dispositivo.

Estrutura esperada no RTDB (gravada pela placa em `src/weather_station_board`):

```
<MAC>/
  t_registro: 60
  registros/
    2026-12-02T15:30:00Z: { t: 23.4, h: 61.2 }
```

O `<MAC>` é o endereço MAC da placa sem os dois-pontos (ex: `A1B2C3D4E5F6`), impresso no Serial Monitor no boot.

## Pré-requisitos

- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- Firebase CLI: `npm install -g firebase-tools`
- FlutterFire CLI: `dart pub global activate flutterfire_cli`

## 1. Gerar o projeto e configurar o Firebase

Este diretório contém só o código-fonte. Gere o resto do projeto (pasta `web/`, etc.) e a configuração do Firebase:

```sh
cd src/weather_dashboard_app
flutter create . --platforms web       # adicione android,ios se quiser
firebase login
firebase use --add                     # escolha o projeto (cria .firebaserc)
flutterfire configure                  # cria lib/firebase_options.dart
flutter pub get
```

O `flutter create .` não sobrescreve o `lib/main.dart` existente, mas cria um `test/widget_test.dart` de exemplo que não compila com este app — pode apagá-lo.

`lib/firebase_options.dart` e `.firebaserc` são locais e estão no `.gitignore`.

## 2. Autenticação

O app faz login com **e-mail/senha**; a placa usa **login anônimo**, só com a API key.

1. Console do Firebase → Authentication → Método de login → ative **E-mail/senha** e **Anônimo**.
2. **Placa** — preencha `FIREBASE_API_KEY` no `secrets.h` (Configurações do projeto → Geral → Chave de API da Web). Não há conta a criar.
3. **Conta do app** — adicione um usuário com seu e-mail/senha, copie o **UID** dele e, no Realtime Database → Dados, crie:
   ```
   usuarios/
     <UID>: true
   ```
   Só usuários listados em `usuarios` conseguem usar o app. Isso impede que alguém que crie uma conta pela API pública acesse os dados.

## 3. Rodar localmente

```sh
flutter run -d chrome
```

Para informar qual dispositivo exibir, use uma das opções:

- digite o MAC na tela inicial;
- na web, passe na URL: `http://localhost:xxxx/?device=A1B2C3D4E5F6`;
- ou fixe no build: `flutter run -d chrome --dart-define=DEVICE_ID=A1B2C3D4E5F6`.

## 4. Publicar no Firebase Hosting

O `firebase.json` já aponta o Hosting para `build/web` e as regras do RTDB para `database.rules.json`.

```sh
flutter build web --release
firebase deploy --only hosting,database
```

O app fica em `https://<seu-projeto>.web.app/?device=<MAC>`.

Para atualizar depois, repita os dois comandos (use `--only hosting` se não alterar as regras).

## Regras do banco (`database.rules.json`)

| Caminho | Usuário do app (em `usuarios`) | Login anônimo (placa) | Sem login |
|---|---|---|---|
| `<MAC>` e `registros` (leitura) | sim | não | não |
| `<MAC>/t_registro` (leitura) | sim | sim | não |
| `<MAC>/t_registro` (escrita, 5–86400) | sim | só se ainda não existir | não |
| `<MAC>/registros/<ts>` (escrita, `{t, h}` numéricos) | não | sim, sem sobrescrever | não |
| `usuarios` | não (gerenciado pelo Console) | não | não |

**Limitação:** a API key não é secreta (ela também vai no app web publicado). Qualquer pessoa com ela pode fazer login anônimo e **inserir** registros falsos em qualquer `<MAC>`. As regras impedem que ela leia dados, altere o intervalo ou sobrescreva registros existentes.
