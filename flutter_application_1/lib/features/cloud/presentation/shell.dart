import '../../../core/result.dart';

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:talker_flutter/talker_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fl_chart/fl_chart.dart';

import '../../../app/di/injection.dart';
import '../../../core/base/feed.dart';
import '../../menu/presentation/widgets/glass_dish_card.dart';
import '../../menu/presentation/widgets/dish_artwork.dart';
import '../data/services.dart';
import '../domain/cafe.dart';
import 'cubits.dart';
part 'menu.dart';
part 'orders.dart';
part 'booking.dart';
part 'support.dart';
part 'admin.dart';

Services get api => di<Services>();

extension ViewTools on BuildContext {
  ThemeData get theme => Theme.of(this);
  void note(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(this)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<T?> page<T>(Widget child) =>
      Navigator.push<T>(this, MaterialPageRoute(builder: (_) => child));
}

extension Money on num {
  String get money => '$this сом';
}

extension Moment on DateTime {
  String get formatted =>
      '${toIso8601String().substring(0, 10)} · ${clock(this)}';
}

extension Phone on String {
  bool get validPhone => RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(this);
}

extension Label on RowData {
  String get label => statusNames[this['status']] ?? this['status'].toString();
}

Future<bool> attempt(BuildContext ctx, Future<void> Function() fn) async {
  try {
    await fn();
    return true;
  } catch (e) {
    if (ctx.mounted) {
      ctx.note(
        e is String
            ? e
            : 'Не удалось выполнить действие. Проверьте сеть и доступ.',
      );
    }
    return false;
  }
}

Future<String?> ask(
  BuildContext ctx,
  String title, {
  String initial = '',
}) async {
  var text = initial;
  return showDialog<String>(
    context: ctx,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: text,
        autofocus: true,
        onChanged: (v) => text = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, text.trim()),
          child: const Text('Готово'),
        ),
      ],
    ),
  );
}

class Feed extends StatelessWidget {
  final String source, role, branch;
  final Widget Function(List<RowData>) builder;
  final bool allowEmpty;
  const Feed(
    this.source,
    this.builder, {
    this.role = 'guest',
    this.branch = '',
    this.allowEmpty = false,
    super.key,
  });
  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ValueKey((source, role, branch, api.uid)),
    create: (_) => FeedCubit(di<WatchFeed>(), source, branch, role)..load(),
    child: BlocConsumer<FeedCubit, PaginatedState<RowData>>(
      listener: (ctx, state) {
        if (state.error != null) ctx.note(state.error!);
      },
      builder: (ctx, state) {
        final vm = ctx.read<FeedCubit>();
        if (state.error != null) {
          return Center(
            child: FilledButton(
              onPressed: vm.load,
              child: const Text('Повторить'),
            ),
          );
        }
        if (state.data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = state.data!;
        if (rows.isEmpty && !allowEmpty) {
          return Center(
            child: TextButton(
              onPressed: vm.load,
              child: const Text('Пока пусто · обновить'),
            ),
          );
        }
        return Column(
          children: [
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.depth == 0 &&
                      n.metrics.axis == Axis.vertical &&
                      n.metrics.extentAfter < 160 &&
                      n is ScrollUpdateNotification &&
                      state.more) {
                    vm.load(next: true);
                  }
                  return false;
                },
                child: RefreshIndicator(
                  onRefresh: () async {
                    vm.load();
                  },
                  child: builder(rows),
                ),
              ),
            ),
            if (state.phase == Phase.loading)
              const LinearProgressIndicator()
            else if (state.more)
              TextButton(
                onPressed: () => vm.load(next: true),
                child: const Text('Показать ещё'),
              ),
          ],
        );
      },
    ),
  );
}

class CloudApp extends StatefulWidget {
  const CloudApp({super.key});
  @override
  State<CloudApp> createState() => _CloudAppState();
}

class _CloudAppState extends State<CloudApp> {
  final nav = GlobalKey<NavigatorState>();
  late final session = api.session;
  late String branch = api.branch;
  String? registered;
  RowData? pending;
  bool dark = true;
  @override
  void initState() {
    super.initState();
    api
        .notifications((data) {
          if (mounted) setState(() => pending = data);
        })
        .catchError((_) {
          api.logger.warning('Notifications unavailable');
        });
  }

  @override
  Widget build(BuildContext context) {
    ThemeData make(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff8e622d),
        brightness: b,
      ),
      appBarTheme: const AppBarTheme(centerTitle: false),
    );
    return MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      title: api.dev ? 'FoodPoint Dev' : 'FoodPoint',
      theme: make(Brightness.light),
      darkTheme: make(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: StreamBuilder<RowData?>(
        stream: session,
        builder: (ctx, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final id = s.data?['id'] as String?;
          if (id == null) {
            registered = null;
            return home(ctx, {'role': 'guest'});
          }
          return StreamBuilder<RowData?>(
            key: ValueKey(id),
            stream: api.profile(id),
            builder: (c, p) {
              if (p.hasError) {
                return Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: api.logout,
                      child: const Text('Выйти и повторить'),
                    ),
                  ),
                );
              }
              if (p.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              if (p.data == null) return FinishRegistration(key: ValueKey(id));
              final user = p.data!;
              final identity = "$id/${user['role']}/${user['branchId']}";
              if (registered != identity) {
                registered = identity;
                api.trackUser(user);
              }
              return home(c, user);
            },
          );
        },
      ),
    );
  }

  Widget home(BuildContext context, RowData user) {
    final role = user['role'] as String;
    final id = role == 'guest' ? branch : user['branchId'] as String;
    if (id.isEmpty) return Branches(onSelect: choose);
    if (pending != null && api.uid.isNotEmpty) {
      final data = pending!;
      pending = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = data['route'];
        if (route == 'menu') {
          nav.currentState?.popUntil((r) => r.isFirst);
          return;
        }
        context.page(switch (route) {
          'support' => Chat(id, role == 'admin' ? data['id'] : api.uid),
          'bookings' => Bookings(id, role),
          'bonus' => Rewards(user),
          _ => Orders(id, role, focus: data['id']),
        });
      });
    }
    return Home(
      key: ValueKey((id, role, api.uid)),
      branch: id,
      user: user,
      onSelect: choose,
      onTheme: () => setState(() => dark = !dark),
    );
  }

  Future<void> choose(String id) async {
    await api.select(id);
    if (mounted) {
      context.read<BasketCubit>().clear();
      setState(() {
        branch = id;
        registered = null;
      });
    }
  }
}

class FinishRegistration extends StatefulWidget {
  const FinishRegistration({super.key});
  @override
  State<FinishRegistration> createState() => _FinishRegistrationState();
}

class _FinishRegistrationState extends State<FinishRegistration> {
  String name = '';
  bool busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Профиль')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextField(
          onChanged: (v) => name = v,
          decoration: const InputDecoration(labelText: 'Имя'),
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  await attempt(context, () async {
                    await api.register(name);
                    api.event('sign_up');
                  });
                  if (mounted) setState(() => busy = false);
                },
          child: const Text('Завершить регистрацию'),
        ),
        TextButton(onPressed: api.logout, child: const Text('Выйти')),
      ],
    ),
  );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  String phone = '+996', code = '', id = '';
  bool busy = false;
  late final StreamSubscription sub;
  @override
  void initState() {
    super.initState();
    sub = api.session.listen((u) {
      if (u != null && mounted) {
        api.event('login', {'method': 'phone'});
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });
  }

  @override
  void dispose() {
    sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Вход по телефону')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextFormField(
          initialValue: phone,
          enabled: id.isEmpty,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Телефон с кодом страны',
          ),
          onChanged: (v) => phone = v.trim(),
        ),
        if (id.isNotEmpty)
          TextField(
            decoration: const InputDecoration(labelText: 'Код из SMS'),
            keyboardType: TextInputType.number,
            onChanged: (v) => code = v,
          ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  if (!phone.validPhone) {
                    context.note('Проверьте номер телефона');
                    return;
                  }
                  setState(() => busy = true);
                  final ok = await attempt(context, () async {
                    if (id.isEmpty) {
                      await api.sms(
                        phone,
                        (v) {
                          if (mounted) {
                            setState(() {
                              id = v;
                              busy = false;
                            });
                          }
                        },
                        (msg) {
                          if (mounted) {
                            context.note(msg);
                            setState(() => busy = false);
                          }
                        },
                      );
                    } else {
                      await api.verify(id, code);
                    }
                  });
                  if (mounted && (!ok || id.isNotEmpty)) {
                    setState(() => busy = false);
                  }
                },
          child: Text(id.isEmpty ? 'Получить SMS' : 'Войти'),
        ),
        if (id.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => id = ''),
            child: const Text('Изменить номер'),
          ),
      ],
    ),
  );
}

Future<void> maps(String address) => launchUrl(
  Uri.https('2gis.kg', '/osh/search/$address'),
  mode: LaunchMode.externalApplication,
);

class Branches extends StatelessWidget {
  final Future<void> Function(String) onSelect;
  const Branches({required this.onSelect, super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Выберите кафе'),
      actions: [
        if (api.uid.isEmpty)
          TextButton(
            onPressed: () => context.page(const Login()),
            child: const Text('Войти'),
          ),
      ],
    ),
    body: Feed(
      'branches',
      (rows) => ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          for (final b in rows)
            Card(
              child: ListTile(
                title: Text(b['name']),
                subtitle: Text(
                  "${b['address']}\n${b['openAt']} – ${b['closeAt']} · ${BranchOpen()(b, localNow) ? 'Открыто' : 'Закрыто'}",
                ),
                trailing: IconButton(
                  tooltip: 'Маршрут',
                  onPressed: () => maps(b['address']),
                  icon: const Icon(Icons.directions),
                ),
                onTap: () async {
                  await onSelect(b['id']);
                  if (context.mounted && Navigator.canPop(context)) {
                    Navigator.pop(context);
                  }
                },
              ),
            ),
        ],
      ),
    ),
  );
}

class Home extends StatefulWidget {
  final String branch;
  final RowData user;
  final Future<void> Function(String) onSelect;
  final VoidCallback onTheme;
  const Home({
    super.key,
    required this.branch,
    required this.user,
    required this.onSelect,
    required this.onTheme,
  });
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  late final branch = widget.branch;
  late final role = widget.user['role'] as String;
  late final branchDoc = api.getDoc('branches/$branch');
  @override
  Widget build(BuildContext context) {
    final guest = role == 'guest', admin = role == 'admin';
    final screens = <String, Widget>{
      if (guest) 'Меню': Menu(branch),
      if (guest) 'Корзина': Cart(branch, widget.user),
      if (!guest || api.uid.isNotEmpty) 'Заказы': Orders(branch, role),
      if ((guest && api.uid.isNotEmpty) || admin)
        'Бронь': Bookings(branch, role),
      if (admin) 'Кафе': Management(branch),
      'Профиль': ListView(
        children: [
          ListTile(
            title: Text(widget.user['name'] ?? 'Гость'),
            subtitle: Text(role),
          ),
          if (api.uid.isEmpty)
            ListTile(
              title: const Text('Войти по SMS'),
              onTap: () => context.page(const Login()),
            ),
          if (guest)
            ListTile(
              title: const Text('Выбрать филиал'),
              onTap: () => context.page(Branches(onSelect: widget.onSelect)),
            ),
          if (api.uid.isNotEmpty) ...[
            if (guest)
              ListTile(
                title: Text("Бонусы · ${widget.user['bonusBalance']}"),
                onTap: () => context.page(Rewards(widget.user)),
              ),
            if (admin || guest)
              ListTile(
                title: const Text('Поддержка'),
                onTap: () =>
                    context.page(admin ? Inbox(branch) : Chat(branch, api.uid)),
              ),
            for (final k in {
              'orders': 'Заказы',
              'support': 'Чат',
              'bookings': 'Брони',
              'bonus': 'Бонусы',
              'promo': 'Акции',
            }.entries)
              SwitchListTile(
                title: Text(k.value),
                value: widget.user['notifySettings']?[k.key] ?? true,
                onChanged: (v) => attempt(context, () async {
                  await api.run('settings', {
                    'fields': {
                      'notifySettings': {k.key: v},
                    },
                  });
                  if (k.key == 'promo') {
                    await api.trackUser({
                      ...widget.user,
                      'notifySettings': {'promo': v},
                    });
                  }
                }),
              ),
            ListTile(
              title: const Text('Выйти'),
              onTap: () async {
                context.read<BasketCubit>().clear();
                await api.logout();
              },
            ),
          ],
          ListTile(title: const Text('Сменить тему'), onTap: widget.onTheme),
          if (api.dev)
            ListTile(
              title: const Text('Логи Talker'),
              onTap: () => context.page(TalkerScreen(talker: api.logger)),
            ),
        ],
      ),
    };
    return Scaffold(
      appBar: AppBar(
        title: FutureBuilder(
          future: branchDoc,
          builder: (_, s) => Text(
            s.data?['name'] ?? 'FoodPoint',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20.sp.clamp(18, 26),
            ),
          ),
        ),
      ),
      body: IndexedStack(index: tab, children: screens.values.toList()),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: [
          for (final k in screens.keys)
            NavigationDestination(
              label: k,
              icon: k == 'Корзина'
                  ? BlocSelector<BasketCubit, List<BasketLine>, int>(
                      selector: (list) =>
                          list.fold(0, (s, l) => s + l.quantity),
                      builder: (_, n) => Badge(
                        isLabelVisible: n > 0,
                        label: Text('$n'),
                        child: const Icon(Icons.shopping_bag_outlined),
                      ),
                    )
                  : Icon(switch (k) {
                      'Заказы' => Icons.receipt_long,
                      'Бронь' => Icons.chair_outlined,
                      'Профиль' => Icons.person_outline,
                      'Кафе' => Icons.dashboard_outlined,
                      _ => Icons.restaurant_menu,
                    }),
            ),
        ],
      ),
    );
  }
}
