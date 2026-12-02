import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart'; // gerado por `flutterfire configure` (não rastreado)

const maxPontos = 200; // quantidade de leituras exibidas

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (_, snap) => snap.data == null ? const Login() : const Dashboard(),
    ),
  ));
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), senha = TextEditingController();
  String? erro;

  Future<void> entrar() async {
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email.text.trim(), password: senha.text);
    } on FirebaseAuthException catch (e) {
      setState(() => erro = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: email, decoration: const InputDecoration(labelText: 'E-mail')),
              TextField(
                controller: senha,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha'),
                onSubmitted: (_) => entrar(),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: entrar, child: const Text('Entrar')),
              if (erro != null) Text(erro!, style: const TextStyle(color: Colors.red)),
            ]),
          ),
        ),
      );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  // Dispositivo: ?device=<MAC> na URL, --dart-define=DEVICE_ID=<MAC> ou digitado
  String device = Uri.base.queryParameters['device'] ??
      const String.fromEnvironment('DEVICE_ID');
  final intervaloCtrl = TextEditingController();

  DatabaseReference get ref => FirebaseDatabase.instance.ref(device);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(device.isEmpty ? 'Weather Station' : device),
        actions: [
          IconButton(icon: const Icon(Icons.logout), onPressed: FirebaseAuth.instance.signOut),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: device.isEmpty ? _escolherDevice() : _painel(),
      ),
    );
  }

  Widget _escolherDevice() => Center(
        child: SizedBox(
          width: 300,
          child: TextField(
            decoration: const InputDecoration(labelText: 'MAC do dispositivo (ex: A1B2C3D4E5F6)'),
            onSubmitted: (v) => setState(() => device = v.trim().toUpperCase()),
          ),
        ),
      );

  Widget _painel() => Column(children: [
        _intervalo(),
        const SizedBox(height: 16),
        Expanded(child: _grafico()),
      ]);

  // Lê e define <mac>/t_registro
  Widget _intervalo() => StreamBuilder<DatabaseEvent>(
        stream: ref.child('t_registro').onValue,
        builder: (context, snap) {
          final atual = snap.data?.snapshot.value;
          return Row(children: [
            Text('Intervalo atual: ${atual ?? '-'} s'),
            const SizedBox(width: 16),
            SizedBox(
              width: 100,
              child: TextField(
                controller: intervaloCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Novo (s)'),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: () {
                final v = int.tryParse(intervaloCtrl.text);
                if (v != null && v > 0) ref.child('t_registro').set(v);
              },
            ),
          ]);
        },
      );

  // Últimas leituras em tempo real: <mac>/registros/<UTC ISO8601> = {t, h}
  Widget _grafico() => StreamBuilder<DatabaseEvent>(
        stream: ref.child('registros').orderByKey().limitToLast(maxPontos).onValue,
        builder: (context, snap) {
          final temp = <FlSpot>[], umid = <FlSpot>[];
          for (final r in snap.data?.snapshot.children ?? const <DataSnapshot>[]) {
            final x = DateTime.parse(r.key!).millisecondsSinceEpoch.toDouble();
            final v = r.value as Map;
            temp.add(FlSpot(x, (v['t'] as num).toDouble()));
            umid.add(FlSpot(x, (v['h'] as num).toDouble()));
          }
          if (temp.isEmpty) return const Center(child: Text('Sem leituras'));

          final ultT = temp.last.y, ultH = umid.last.y;
          final span = temp.last.x - temp.first.x;
          return Column(children: [
            Text('Temperatura ${ultT.toStringAsFixed(1)} °C    Umidade ${ultH.toStringAsFixed(1)} %',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Expanded(
              child: LineChart(LineChartData(
                lineBarsData: [_linha(temp, Colors.red), _linha(umid, Colors.blue)],
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: span > 0 ? span / 4 : null,
                      getTitlesWidget: (x, _) => Text(_hora(x), style: const TextStyle(fontSize: 11)),
                    ),
                  ),
                ),
              )),
            ),
          ]);
        },
      );

  LineChartBarData _linha(List<FlSpot> s, Color c) =>
      LineChartBarData(spots: s, color: c, barWidth: 2, dotData: const FlDotData(show: false));

  // Rótulo do eixo X no horário local
  String _hora(double ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.hour)}:${p(d.minute)}';
  }
}
