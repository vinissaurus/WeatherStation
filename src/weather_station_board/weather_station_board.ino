// Weather Station - ESP32-C3 + DHT22 -> Firebase RTDB (REST)
// Bibliotecas: "DHT sensor library" (Adafruit) + core ESP32 (WiFi, HTTPClient)
//
// Estrutura no RTDB:
//   <mac>/t_registro              -> intervalo entre registros (s)
//   <mac>/registros/<UTC ISO8601> -> { t: temperatura (°C), h: umidade (%) }
//
// Autenticação: Firebase Auth anônimo, usando apenas a API key

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <DHT.h>
#include <time.h>
#include "secrets.h"  // WIFI_SSID, WIFI_PASS, FIREBASE_HOST, FIREBASE_API_KEY

#define DHT_PIN   4
#define DHT_TYPE  DHT22
#define T_PADRAO  60                  // intervalo padrão (s) se t_registro não existir
#define TOKEN_TTL (50UL * 60 * 1000)  // renova o ID token (válido por 1h) a cada 50 min

DHT dht(DHT_PIN, DHT_TYPE);
WiFiClientSecure client;
String basePath, idToken, refreshToken;
unsigned long tokenMs = 0;

// Extrai o valor string de "chave" de um JSON simples
String jsonStr(const String& json, const char* chave) {
  int i = json.indexOf(String("\"") + chave + "\"");
  if (i < 0) return "";
  i = json.indexOf('"', json.indexOf(':', i)) + 1;
  return json.substring(i, json.indexOf('"', i));
}

// Login anônimo no Firebase Auth (só com a API key) e obtém o ID token.
// Na primeira vez cria o usuário anônimo; depois renova com o refresh token.
bool autenticar() {
  HTTPClient http;
  int code;
  if (refreshToken == "") {
    http.begin(client, String("https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=") + FIREBASE_API_KEY);
    http.addHeader("Content-Type", "application/json");
    code = http.POST("{\"returnSecureToken\":true}");
  } else {
    http.begin(client, String("https://securetoken.googleapis.com/v1/token?key=") + FIREBASE_API_KEY);
    http.addHeader("Content-Type", "application/x-www-form-urlencoded");
    code = http.POST("grant_type=refresh_token&refresh_token=" + refreshToken);
  }
  String resp = http.getString();
  http.end();
  if (code != 200) {
    Serial.printf("Login falhou (HTTP %d): %s\n", code, resp.c_str());
    refreshToken = "";  // recomeça com um novo usuário anônimo
    return false;
  }
  bool novo = refreshToken == "";
  idToken = jsonStr(resp, novo ? "idToken" : "id_token");
  refreshToken = jsonStr(resp, novo ? "refreshToken" : "refresh_token");
  tokenMs = millis();
  return true;
}

// Faz uma requisição REST ao RTDB e retorna o corpo (ou "" em erro)
String rtdb(const char* method, const String& path, const String& body = "") {
  if ((idToken == "" || millis() - tokenMs > TOKEN_TTL) && !autenticar()) return "";
  HTTPClient http;
  http.begin(client, String("https://") + FIREBASE_HOST + path + ".json?auth=" + idToken);
  int code = http.sendRequest(method, body);
  String resp = (code == 200) ? http.getString() : "";
  if (code != 200) Serial.printf("%s %s -> HTTP %d\n", method, path.c_str(), code);
  if (code == 401) idToken = "";  // força novo login na próxima chamada
  http.end();
  return resp;
}

void conectarWiFi() {
  if (WiFi.status() == WL_CONNECTED) return;
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  while (WiFi.status() != WL_CONNECTED) delay(500);
}

void setup() {
  Serial.begin(115200);
  dht.begin();
  client.setInsecure();  // sem validação de certificado (simplicidade)

  WiFi.mode(WIFI_STA);
  conectarWiFi();

  String mac = WiFi.macAddress();
  mac.replace(":", "");
  basePath = "/" + mac;
  Serial.println("Device: " + mac);

  configTime(0, 0, "pool.ntp.org", "time.google.com");  // UTC
  struct tm t;
  while (!getLocalTime(&t)) delay(500);

  // Cria t_registro com valor padrão caso ainda não exista
  String tr = rtdb("GET", basePath + "/t_registro");
  if (tr == "null") rtdb("PUT", basePath + "/t_registro", String(T_PADRAO));
}

void loop() {
  conectarWiFi();

  float temp = dht.readTemperature();
  float umid = dht.readHumidity();

  if (!isnan(temp) && !isnan(umid)) {
    char chave[21];
    time_t agora = time(nullptr);
    strftime(chave, sizeof(chave), "%Y-%m-%dT%H:%M:%SZ", gmtime(&agora));

    String json = "{\"t\":" + String(temp, 1) + ",\"h\":" + String(umid, 1) + "}";
    rtdb("PUT", basePath + "/registros/" + chave, json);
    Serial.printf("%s  T=%.1f  H=%.1f\n", chave, temp, umid);
  } else {
    Serial.println("Falha na leitura do DHT22");
  }

  // Lê o intervalo atual do RTDB (permite alterar remotamente)
  long intervalo = rtdb("GET", basePath + "/t_registro").toInt();
  if (intervalo <= 0) intervalo = T_PADRAO;
  delay(intervalo * 1000UL);
}
