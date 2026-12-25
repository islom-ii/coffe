part of 'shell.dart';

class Orders extends StatefulWidget {
  final String branch, role;
  final String? focus;
  const Orders(this.branch, this.role, {this.focus, super.key});
  @override
  State<Orders> createState() => _OrdersState();
}

class _OrdersState extends State<Orders> {
  late final b = widget.branch, r = widget.role;
  String? filter;
  late final feed = OrdersFeed();
  @override
  void initState() {
    super.initState();
    if (r == 'admin' || r == 'kitchen') feed.listen(b, r);
  }

  @override
  void dispose() {
    feed.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.focus == null ? null : AppBar(title: const Text('Заказ')),
    body: Feed('orders', role: r, branch: b, (rows) {
      if (r == 'kitchen') {
        return LayoutBuilder(
          builder: (_, box) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final status in ['accepted', 'cooking', 'ready'])
                  SizedBox(
                    width: (box.maxWidth / 3).clamp(305, 540),
                    child: Column(
                      children: [
                        Text(
                          statusNames[status]!,
                          style: context.theme.textTheme.titleLarge,
                        ),
                        Expanded(
                          child: ListView(
                            children: [
                              for (final o in rows)
                                if (o['status'] == status)
                                  Ticket(o, r, key: ValueKey(o['id'])),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      final shift = rows.where(
        (o) =>
            o['status'] == 'completed' &&
            o['payment'] == 'cash' &&
            bishkek(o['completedAt'] ?? o['createdAt']).day == localNow.day,
      );
      return Column(
        children: [
          if (r == 'courier')
            Text(
              'Наличные за день · ${shift.fold<int>(0, (s, o) => s + (o['total'] as int))} сом',
            ),
          if (r == 'admin')
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final k in [null, ...statusNames.keys])
                    ChoiceChip(
                      label: Text(
                        "${statusNames[k] ?? 'Все'} · ${rows.where((o) => k == null || o['status'] == k).length}",
                      ),
                      selected: filter == k,
                      onSelected: (_) => setState(() => filter = k),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                for (final o in rows)
                  if ((filter == null || filter == o['status']) &&
                      (widget.focus == null || widget.focus == o['id']))
                    Ticket(o, r, key: ValueKey(o['id'])),
                if (widget.focus != null &&
                    !rows.any((o) => o['id'] == widget.focus))
                  const Text(
                    'Загрузите следующую страницу или проверьте доступ',
                  ),
              ],
            ),
          ),
        ],
      );
    }),
  );
}

class OrdersFeed {
  StreamSubscription? sub;
  void listen(String branch, String role) {
    Set? seen;
    sub = di<WatchFeed>()('orders', branch, role, 20).listen((result) {
      final data = result is Success<List<RowData>> ? result.value : null;
      if (data == null) return;
      final ids = data
          .where((o) => o['status'] == (role == 'admin' ? 'new' : 'accepted'))
          .map((o) => o['id'])
          .toSet();
      if (seen != null && ids.difference(seen!).isNotEmpty) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.vibrate();
      }
      seen = ids;
    });
  }

  void close() {
    sub?.cancel();
  }
}

class Ticket extends StatelessWidget {
  final RowData o;
  final String role;
  const Ticket(this.o, this.role, {super.key});
  @override
  Widget build(BuildContext context) {
    final id = o['id'],
        s = o['status'],
        admin = role == 'admin',
        guest = role == 'guest',
        kds = role == 'kitchen',
        courier = role == 'courier';
    final lines = (o['items'] as List).cast<RowData>();
    final delivery = o['type'] == 'delivery', inside = o['type'] == 'dineIn';
    Widget move(String next, String title) => FilledButton(
      onPressed: () => attempt(context, () async {
        final reason = next == 'cancelled'
            ? (admin ? await ask(context, 'Причина отмены') : 'Отменено гостем')
            : '';
        if (reason == null) return;
        await api.run('move', {'id': id, 'to': next, 'reason': reason});
        if (next == 'ready') {
          api.event('kds_order_ready', {
            'minutes':
                (DateTime.now().millisecondsSinceEpoch - o['acceptedAt']) ~/
                60000,
          });
        }
      }),
      child: Text(title),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  delivery
                      ? Icons.delivery_dining
                      : inside
                      ? Icons.table_restaurant
                      : Icons.shopping_bag_outlined,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "№ ${o['number']} · ${o.label}",
                    style: context.theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            if (s != 'cancelled')
              TweenAnimationBuilder<double>(
                tween: Tween(
                  begin: 0,
                  end: (statusNames.keys.toList().indexOf(s) + 1) / 6,
                ),
                duration: const Duration(milliseconds: 450),
                builder: (_, v, _) => LinearProgressIndicator(value: v),
              ),
            if (kds)
              StreamBuilder(
                stream: Stream.periodic(const Duration(seconds: 10)),
                builder: (_, snap) {
                  final m =
                      (DateTime.now().millisecondsSinceEpoch -
                          o['acceptedAt']) ~/
                      60000;
                  return Text(
                    '$m мин',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: m >= 25
                          ? Colors.red
                          : m >= 15
                          ? Colors.amber
                          : null,
                    ),
                  );
                },
              ),
            Text(
              delivery
                  ? o['address']
                  : inside
                  ? "Стол ${o['tableNo']}"
                  : 'Самовывоз',
            ),
            Text(
              "К ${bishkek(o['scheduledAt']).formatted} · приборов ${o['persons']}",
            ),
            if (o['comment'] != '')
              Text(o['comment'], style: context.theme.textTheme.titleMedium),
            for (final (i, l) in lines.indexed)
              Row(
                children: [
                  if (kds)
                    Checkbox(
                      value: l['done'],
                      onChanged: s != 'cooking'
                          ? null
                          : (v) => attempt(context, () async {
                              await api.run('check', {
                                'id': id,
                                'index': i,
                                'done': v,
                              });
                            }),
                    ),
                  Expanded(
                    child: Text(
                      "${l['quantity']} × ${l['title']}  ${(l['modifiers'] as List).map((m) => m['title']).join(', ')}",
                      style: kds ? context.theme.textTheme.titleLarge : null,
                    ),
                  ),
                ],
              ),
            Text(
              "${o['total']} сом · ${o['payment'] == 'cash'
                  ? 'Наличные'
                  : inside
                  ? 'У официанта'
                  : 'Карта (демо)'}",
            ),
            if (o['cancelReason'] != null) Text(o['cancelReason']),
            if (o['courier'] != null) Text("Курьер · ${o['courier']}"),
            if (guest)
              ExpansionTile(
                title: const Text('Этапы заказа'),
                children: [
                  for (final step in o['statusHistory'])
                    ListTile(
                      title: Text(statusNames[step['status']]!),
                      subtitle: Text(bishkek(step['at']).formatted),
                    ),
                ],
              ),
            Wrap(
              spacing: 6,
              children: [
                if (admin && s == 'new') move('accepted', 'Принять'),
                if ((guest && s == 'new') ||
                    (admin && !['completed', 'cancelled'].contains(s)))
                  move('cancelled', admin ? 'Отклонить' : 'Отменить'),
                if (kds && s == 'accepted') move('cooking', 'Начать'),
                if (kds && s == 'cooking') move('ready', 'Готово'),
                if (admin && s == 'ready' && !delivery)
                  move('completed', 'Выдать'),
                if (admin &&
                    delivery &&
                    ['accepted', 'ready', 'cooking'].contains(s))
                  OutlinedButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      builder: (c) => Feed(
                        'users',
                        branch: o['branchId'],
                        role: role,
                        (users) => ListView(
                          children: [
                            for (final u in users)
                              ListTile(
                                title: Text(u['name']),
                                onTap: () => attempt(c, () async {
                                  await api.run('assign', {
                                    'id': id,
                                    'courierId': u['id'],
                                  });
                                  if (c.mounted) Navigator.pop(c);
                                }),
                              ),
                          ],
                        ),
                      ),
                    ),
                    child: const Text('Назначить курьера'),
                  ),
                if (courier && s == 'ready') move('onTheWay', 'Забрал'),
                if (courier && s == 'onTheWay') move('completed', 'Доставил'),
                if (courier)
                  TextButton(
                    onPressed: () => maps(o['address']),
                    child: const Text('2ГИС'),
                  ),
                if (courier || guest && o['courierPhone'] != null)
                  TextButton(
                    onPressed: () => launchUrl(
                      Uri(
                        scheme: 'tel',
                        path: courier ? o['phone'] : o['courierPhone'],
                      ),
                    ),
                    child: const Text('Позвонить'),
                  ),
                if (guest)
                  TextButton(
                    onPressed: () =>
                        context.page(Chat(o['branchId'], api.uid, order: id)),
                    child: const Text('Поддержка'),
                  ),
                if (guest && s == 'completed')
                  TextButton(
                    onPressed: () => review(context, id),
                    child: const Text('Оценить'),
                  ),
                if (guest)
                  TextButton(
                    onPressed: () => attempt(context, () async {
                      final basket = context.read<BasketCubit>();
                      int skipped = 0;
                      for (final l in lines) {
                        final dish = await api.getDoc("dishes/${l['dishId']}");
                        if (dish == null ||
                            dish['isHidden'] == true ||
                            await api.getDoc(
                                  "branches/${widgetBranch()}/stopList/${l['dishId']}",
                                ) !=
                                null) {
                          skipped++;
                          continue;
                        }
                        final opts = <RowData>[
                          for (final g in dish['modifierGroups'] ?? [])
                            for (final op in g['options'])
                              if ((l['modifiers'] as List).any(
                                (m) => m['id'] == op['id'],
                              ))
                                op,
                        ];
                        if (opts.length != l['modifiers'].length) {
                          skipped++;
                          continue;
                        }
                        basket.change(
                          {...dish, 'id': l['dishId']},
                          opts,
                          l['quantity'],
                        );
                      }
                      api.event('reorder');
                      if (context.mounted) {
                        context.note(
                          skipped > 0
                              ? 'Пропущено недоступных позиций: $skipped'
                              : 'Добавлено по текущим ценам',
                        );
                      }
                    }),
                    child: const Text('Повторить'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String widgetBranch() => api.branch;
}

void review(BuildContext context, String id) {
  int rating = 5;
  String text = '';
  final tags = <String>{};
  showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (_, set) => AlertDialog(
        title: Text('Оценка · $rating'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Slider(
                value: rating.toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                onChanged: (v) => set(() => rating = v.round()),
              ),
              Wrap(
                children: [
                  for (final t in ['Вкусно', 'Быстро', 'Холодное'])
                    FilterChip(
                      label: Text(t),
                      selected: tags.contains(t),
                      onSelected: (v) =>
                          set(() => v ? tags.add(t) : tags.remove(t)),
                    ),
                ],
              ),
              TextField(onChanged: (v) => text = v),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => attempt(ctx, () async {
              await api.run('review', {
                'id': id,
                'rating': rating,
                'tags': tags.toList(),
                'text': text,
              });
              api.event('review_left');
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: const Text('Отправить'),
          ),
        ],
      ),
    ),
  );
}

class Rewards extends StatelessWidget {
  final RowData user;
  const Rewards(this.user, {super.key});
  @override
  Widget build(BuildContext context) {
    final spent = user['totalSpent'] as int,
        level = LoyaltyLevel.forSpend(spent);
    return Scaffold(
      appBar: AppBar(title: const Text('Карта гостя')),
      body: Column(
        children: [
          QrImageView(data: api.uid, size: 145, backgroundColor: Colors.white),
          Text(
            "${user['loyaltyLevel']} · ${level.rate}% · ${user['bonusBalance']} бонусов",
          ),
          if (level != LoyaltyLevel.gold) ...[
            LinearProgressIndicator(
              value:
                  (spent - level.threshold) /
                  (LoyaltyLevel.values[level.index + 1].threshold -
                      level.threshold),
            ),
            Text(
              'До следующего уровня ${LoyaltyLevel.values[level.index + 1].threshold - spent} сом',
            ),
          ],
          Expanded(
            child: Feed(
              'bonusHistory',
              (r) => ListView(
                children: [
                  for (final v in r)
                    ListTile(
                      title: Text("${v['amount']} бонусов"),
                      subtitle: Text(bishkek(v['createdAt']).formatted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
