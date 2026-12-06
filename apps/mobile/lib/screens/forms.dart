// Formularios: plantillas publicadas por la empresa (app_forms), carga offline e historial.
// Esquema = el de la web (apps/web/src/lib/forms.ts): {fields:[{key,label,type,required,options?}]}.
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../theme.dart';

class FormsScreen extends StatefulWidget {
  const FormsScreen({super.key});

  @override
  State<FormsScreen> createState() => _FormsScreenState();
}

class _FormsScreenState extends State<FormsScreen> {
  List<Map<String, dynamic>>? _templates;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await rpc('app_forms');
    if (!mounted) return;
    setState(() {
      _offline = r == null;
      if (r is List) _templates = r.cast<Map<String, dynamic>>();
    });
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ValueListenableBuilder<Map<String, dynamic>?>(
        valueListenable: svc,
        builder: (context, s, _) {
          final log = (s?['forms'] as List? ?? const []).cast<Map<String, dynamic>>();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              if (_offline) const _Notice('Sin conexión: no se pudo actualizar la lista.'),
              const Section('Completar'),
              if (_templates == null && !_offline)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if ((_templates ?? const []).isEmpty)
                const _Empty(Icons.assignment_outlined, 'Tu empresa todavía no publicó formularios.')
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final (i, t) in _templates!.indexed) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        leading: const Icon(Icons.assignment_outlined),
                        title: Text(t['name'] as String? ?? 'Formulario'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(context,
                            MaterialPageRoute<void>(builder: (_) => FormFillPage(template: t))),
                      ),
                    ],
                  ]),
                ),
              const Section('Historial'),
              if (log.isEmpty)
                const _Empty(Icons.history_rounded, 'Todavía no enviaste formularios desde este teléfono.')
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final (i, f) in log.indexed) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        title: Text(f['name'] as String? ?? 'Formulario'),
                        subtitle: Text(_when(f['ts'] as String?), style: const TextStyle(color: C.muted)),
                        trailing: f['sent'] == true
                            ? const StatusChip('Enviado', C.online)
                            : const StatusChip('Pendiente', C.recent),
                      ),
                    ],
                  ]),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _when(String? iso) {
  final t = DateTime.tryParse(iso ?? '')?.toLocal();
  return t == null ? '' : '${ddmm(t)} ${hhmm(t)}';
}

class FormFillPage extends StatefulWidget {
  const FormFillPage({super.key, required this.template, this.taskId});

  final Map<String, dynamic> template;
  final String? taskId;

  @override
  State<FormFillPage> createState() => _FormFillPageState();
}

class _FormFillPageState extends State<FormFillPage> {
  final _key = GlobalKey<FormState>();
  final _data = <String, Object?>{};

  List<Map<String, dynamic>> get _fields =>
      ((widget.template['schema'] as Map?)?['fields'] as List? ?? const []).whereType<Map<String, dynamic>>().toList();

  void _submit() {
    if (!(_key.currentState?.validate() ?? false)) return;
    _key.currentState!.save();
    send({
      'cmd': 'form',
      'template_id': widget.template['id'],
      'name': widget.template['name'],
      'task_id': widget.taskId,
      'data': _data,
    });
    Navigator.pop(context, true);
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Formulario guardado. Se envía ahora o en cuanto haya señal.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.template['name'] as String? ?? 'Formulario')),
      body: Form(
        key: _key,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final f in _fields) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _submit, child: const Text('Enviar')),
          ],
        ),
      ),
    );
  }

  Widget _field(Map<String, dynamic> f) {
    final key = f['key'] as String;
    final label = '${f['label']}${f['required'] == true ? ' *' : ''}';
    final req = f['required'] == true;
    String? need(Object? v) => req && (v == null || '$v'.trim().isEmpty) ? 'Obligatorio' : null;
    switch (f['type']) {
      case 'textarea':
        return TextFormField(
            decoration: InputDecoration(labelText: label),
            minLines: 3,
            maxLines: 6,
            validator: need,
            onSaved: (v) => _data[key] = v?.trim());
      case 'number':
        return TextFormField(
            decoration: InputDecoration(labelText: label),
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            validator: (v) => need(v) ?? (v != null && v.isNotEmpty && num.tryParse(v.replaceAll(',', '.')) == null
                ? 'Tiene que ser un número'
                : null),
            onSaved: (v) => _data[key] = v == null || v.isEmpty ? null : num.parse(v.replaceAll(',', '.')));
      case 'select':
        final opts = (f['options'] as List? ?? const []).cast<String>();
        return DropdownButtonFormField<String>(
            decoration: InputDecoration(labelText: label),
            items: [for (final o in opts) DropdownMenuItem(value: o, child: Text(o))],
            onChanged: (_) {},
            validator: need,
            onSaved: (v) => _data[key] = v);
      case 'checkbox':
        return FormField<bool>(
          initialValue: false,
          onSaved: (v) => _data[key] = v ?? false,
          builder: (st) => CheckboxListTile(
            value: st.value ?? false,
            onChanged: st.didChange,
            title: Text(f['label'] as String),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
        );
      case 'date':
        return FormField<DateTime>(
          validator: need,
          onSaved: (v) => _data[key] = v == null
              ? null
              : '${v.year}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}',
          builder: (st) => InkWell(
            onTap: () async {
              final d = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: st.value ?? DateTime.now());
              if (d != null) st.didChange(d);
            },
            child: InputDecorator(
              decoration: InputDecoration(labelText: label, errorText: st.errorText),
              child: Text(st.value == null ? 'Elegir fecha' : '${ddmm(st.value!)}/${st.value!.year}'),
            ),
          ),
        );
      default:
        return TextFormField(
            decoration: InputDecoration(labelText: label), validator: need, onSaved: (v) => _data[key] = v?.trim());
    }
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(children: [
            Icon(icon, color: C.faint),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(color: C.muted))),
          ]),
        ),
      );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: StatusChip(text, C.recent),
      );
}
