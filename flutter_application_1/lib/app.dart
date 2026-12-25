import 'package:foodpoint/core/cafe_store.dart';
import 'package:foodpoint/core/widgets/order_board.dart';
import 'package:material_ui/material_ui.dart';

import 'core/enums.dart';
import 'core/theme.dart';
import 'core/auth/user_session.dart';
import 'core/widgets/staff_role_scaffold.dart';
import 'core/widgets/glass_widgets.dart';
import 'core/widgets/winter_snow_background.dart';
import 'features/auth/presentation/pages/auth_register_page.dart';
import 'features/admin/presentation/pages/admin_menu_status_page.dart';
import 'features/admin/presentation/pages/admin_profile_hub_page.dart';
import 'features/courier/presentation/pages/courier_world_map_page.dart';
import 'features/kitchen/presentation/pages/kitchen_recipe_page.dart';
import 'features/kitchen/domain/kitchen_recipe.dart';
import 'features/kitchen/presentation/pages/add_kitchen_dish_sheet.dart';
import 'features/menu/presentation/pages/foodpoint_shell_page.dart';
import 'core/localization/foodpoint_locale.dart';

class FoodPointApp extends StatefulWidget {
  final bool isHolidayThemeEnabled;

  const FoodPointApp({super.key, this.isHolidayThemeEnabled = true});

  @override
  State<FoodPointApp> createState() => _FoodPointAppState();
}

class _FoodPointAppState extends State<FoodPointApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  ThemeMode _themeMode = ThemeMode.dark;

  bool get _holiday =>
      widget.isHolidayThemeEnabled &&
      (DateTime.now().month == 12 ||
          DateTime.now().month == 1 ||
          cafe.prefs == null);
  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.light
          ? ThemeMode.dark
          : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'FoodPoint',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _themeMode,
      builder: (context, child) => WinterSnowBackground(
        enabled: _holiday,
        isDark: _themeMode == ThemeMode.dark,
        child: child ?? const SizedBox.shrink(),
      ),
      home: ValueListenableBuilder<UserProfileSession?>(
        valueListenable: currentUserSession,
        builder: (context, session, _) {
          if (session == null) {
            return const AuthRegisterPage();
          }

          final role = !demoStaff
              ? UserRole.guest
              : UserRole.values.firstWhere(
                  (item) => item.name == session.role,
                  orElse: () => UserRole.guest,
                );

          if (role == UserRole.guest) {
            return FoodPointShellPage(
              key: ValueKey(session.phone),
              isDark: _themeMode == ThemeMode.dark,
              isHolidayThemeEnabled: _holiday,
              onToggleDark: (isDark) {
                setState(() {
                  _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
                });
              },
              onSwitchRole: _openRoleSwitcher,
              onLogout: () => currentUserSession.value = null,
            );
          }

          return StaffRoleScaffold(
            title: role.title,
            extraActions: [
              IconButton(
                tooltip: 'Заказы',
                onPressed: () =>
                    openOrders(_navigatorKey.currentContext!, role.name),
                icon: const Icon(Icons.receipt_long_outlined),
              ),
              if (role == UserRole.kitchen)
                IconButton(
                  tooltip: 'Добавить блюдо',
                  onPressed: _openKitchenDishSheet,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              if (demoStaff)
                IconButton(
                  tooltip: 'Switch role',
                  onPressed: _openRoleSwitcher,
                  icon: const Icon(Icons.switch_account_outlined),
                ),
              IconButton(
                tooltip: 'Theme',
                onPressed: _toggleTheme,
                icon: Icon(
                  _themeMode == ThemeMode.light
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                ),
              ),
            ],
            body: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _buildBody(role),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return AdminProfileHubPage(
          onOpenStats: _openAdminStats,
          onOpenMenu: _openAdminMenu,
          onOpenSettings: _openAdminSettings,
        );
      case UserRole.kitchen:
        return const KitchenRecipePage();
      case UserRole.courier:
        return const CourierWorldMapPage();
      case UserRole.guest:
        throw StateError('Guest role is rendered by FoodPointShellPage.');
    }
  }

  Future<void> _openKitchenDishSheet() async {
    final navigatorContext = _navigatorKey.currentContext;
    if (navigatorContext == null) return;
    final recipe = await showAddKitchenDishSheet(navigatorContext);
    if (recipe == null) return;
    kitchenAddedDishes.value = [...kitchenAddedDishes.value, recipe];
  }

  Future<void> _openRoleSwitcher() async {
    final navigatorContext = _navigatorKey.currentContext;
    if (navigatorContext == null) return;
    final role = await showModalBottomSheet<UserRole>(
      context: navigatorContext,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SafeArea(
        child: GlassPanel(
          radius: 24,
          blurSigma: 18,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: UserRole.values
                .map(
                  (item) => ListTile(
                    leading: Icon(item.icon),
                    title: Text(item.title),
                    trailing: currentUserSession.value?.role == item.name
                        ? const Icon(Icons.check_circle)
                        : null,
                    onTap: () => Navigator.pop(context, item),
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
    if (role != null) {
      final session = currentUserSession.value;
      if (session != null) {
        currentUserSession.value = session.copyWith(role: role.name);
      }
    }
  }

  void _openAdminStats() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => const OrderBoard('admin')),
    );
  }

  void _openAdminMenu() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => const AdminMenuStatusPage()),
    );
  }

  void _openAdminSettings() {
    final navigatorContext = _navigatorKey.currentContext;
    if (navigatorContext == null) return;
    showModalBottomSheet<void>(
      context: navigatorContext,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ValueListenableBuilder<AppLanguage>(
          valueListenable: foodPointLanguage,
          builder: (context, language, _) => RadioGroup<AppLanguage>(
            groupValue: language,
            onChanged: (value) {
              if (value != null) foodPointLanguage.value = value;
              Navigator.pop(context);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in AppLanguage.values)
                  RadioListTile<AppLanguage>(
                    value: option,
                    title: Text(option.nativeName),
                  ),
                SwitchListTile(
                  value: _themeMode == ThemeMode.dark,
                  title: const Text('Тёмная тема'),
                  onChanged: (_) {
                    Navigator.pop(context);
                    _toggleTheme();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CartPage extends StatelessWidget {
  final int cartCount;
  const CartPage({super.key, required this.cartCount});

  @override
  Widget build(BuildContext context) {
    if (cartCount == 0) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_bag_outlined, size: 64),
            SizedBox(height: 12),
            Text('Your cart is empty'),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Your cart',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Expanded(child: Text('Items')),
                Text('$cartCount'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: () {}, child: const Text('Place order')),
      ],
    );
  }
}

class BookingsPage extends StatelessWidget {
  const BookingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Table booking',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        const TextField(decoration: InputDecoration(labelText: 'Guest count')),
        const SizedBox(height: 12),
        const TextField(
          decoration: InputDecoration(
            labelText: 'Date and time',
            prefixIcon: Icon(Icons.calendar_today_outlined),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Booking request ready')),
            );
          },
          child: const Text('Find a table'),
        ),
      ],
    );
  }
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const CircleAvatar(radius: 36, child: Icon(Icons.person, size: 38)),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'Guest',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 24),
        const Card(
          child: ListTile(
            leading: Icon(Icons.account_balance_wallet_outlined),
            title: Text('Loyalty'),
            trailing: Text('0 som'),
          ),
        ),
        const Card(
          child: ListTile(
            leading: Icon(Icons.receipt_long_outlined),
            title: Text('Order history'),
            trailing: Icon(Icons.chevron_right),
          ),
        ),
        const Card(
          child: ListTile(
            leading: Icon(Icons.support_agent_outlined),
            title: Text('Support'),
            trailing: Icon(Icons.chevron_right),
          ),
        ),
      ],
    );
  }
}
