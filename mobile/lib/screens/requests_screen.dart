import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';

class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final s = context.s;
    final state = AppScope.read(context);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = s('emptyField'));
      return;
    }
    setState(() => _error = null);
    try {
      FocusScope.of(context).unfocus();
      await state.submitRequest(title: _title.text, notes: _notes.text);
      _title.clear();
      _notes.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s('requestSent'))));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.friendlyIn(context.s));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;

    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surface,
      onRefresh: state.refreshRequests,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Text(
                s('requestTitle'),
                style: T.display(24, color: p.ink, wght: 650, spacing: -0.5),
              ),
            ),
          ),
          Text(
            s('requestLede'),
            style: T.body(13.5, color: p.ink2, height: 1.5),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: s('requestFieldTitle'),
              errorText: _error,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: s('requestFieldNotes')),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: state.submittingRequest ? null : _send,
              child: state.submittingRequest
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF1C1405),
                      ),
                    )
                  : Text(s('sendRequest')),
            ),
          ),

          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  s('myRequests').toUpperCase(),
                  style: T.body(11.5, color: p.ink3, wght: 620, spacing: 1.3),
                ),
              ),
              Text(
                '${state.requests.length}',
                style: T.num(13, color: p.ink3, wght: 600),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (state.requests.isEmpty)
            EmptyState(message: s('noRequests'), icon: Icons.forum_outlined)
          else
            for (final request in state.requests)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            request.title,
                            style: T.body(14.5, color: p.ink, wght: 540),
                          ),
                        ),
                        const SizedBox(width: 10),
                        StatusChip(
                          status: request.status,
                          label: s.status(request.status),
                        ),
                      ],
                    ),
                    if (request.notes.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        request.notes.trim(),
                        style: T.body(13, color: p.ink2, height: 1.45),
                      ),
                    ],
                    const SizedBox(height: 7),
                    Text(
                      _date(request.createdAt),
                      style: T.body(11, color: p.ink3),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  static String _date(DateTime at) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${at.day} ${months[at.month - 1]} ${at.year}';
  }
}
