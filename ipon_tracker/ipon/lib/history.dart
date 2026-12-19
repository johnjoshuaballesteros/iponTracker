import 'package:flutter/material.dart';
import 'data.dart';
import 'ui.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, this.area});
  final String? area;
  @override
  createState() => _History();
}

class _History extends State<HistoryScreen> {
  List<Map<String, Object?>> rows = [];
  late String? area = widget.area;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await (await Store.db).query('history', where: area == null ? null : 'area=?', whereArgs: area == null ? null : [area], orderBy: 'id DESC', limit: 300);
    if (mounted) setState(() => rows = r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('History', 'Kasaysayan'))),
        body: Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, children: [
            for (final (v, t) in [(null, tr('All', 'Lahat')), ('ipon', tr('Savings', 'Ipon')), ('pera', tr('Money', 'Pera')), ('utang', 'Utang')])
              ChoiceChip(label: Text(t), selected: area == v, onSelected: (_) { area = v; load(); }),
          ])),
          Expanded(child: rows.isEmpty
              ? Center(child: Text(tr('Nothing here yet.', 'Wala pang laman.')))
              : ListView(children: [
                  for (final x in rows)
                    ListTile(
                        leading: Icon(x['area'] == 'ipon' ? Icons.savings : x['area'] == 'pera' ? Icons.account_balance_wallet : Icons.people),
                        title: Text('${x['text']}'),
                        subtitle: Text(DateTime.fromMillisecondsSinceEpoch(x['at'] as int).toString().substring(0, 16))),
                ])),
        ]),
      );
}
