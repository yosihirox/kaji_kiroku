/// 絞り込み中の帯と、合うものがないときの案内。
library;

import 'package:flutter/material.dart';

import '../../domain/home_filter.dart';
import '../widgets/common.dart';
import '../widgets/store_scope.dart';
import 'filter_sheet.dart';

/// 絞り込み中であることと、その条件。
class HomeFilterBanner extends StatelessWidget {
  const HomeFilterBanner({
    super.key,
    required this.filter,
    required this.onEdit,
    required this.onClear,
  });
  final HomeFilter filter;
  final VoidCallback onEdit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final parts = describeFilter(
      filter,
      genreName: (id) => store.genreById(id).name,
      choreName: (id) => store.choreById(id)?.name,
      memberName: (id) => store.memberById(id)?.name,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Row(
            children: [
              Icon(Icons.filter_alt_rounded, color: scheme.onTertiaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '絞り込み中',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                    Text(
                      parts.join('  ・  '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onTertiaryContainer,
                ),
                onPressed: onClear,
                child: const Text('解除'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 絞り込んだ結果、何もなかったとき。
class HomeNoMatchCard extends StatelessWidget {
  const HomeNoMatchCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 16),
      child: Card(
        child: EmptyState(
          icon: Icons.search_off_rounded,
          title: '条件に合う家事はありません',
          message: '右下の「絞り込み」から条件を変えてみてください。',
        ),
      ),
    );
  }
}
