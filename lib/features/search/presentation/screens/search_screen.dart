import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../indexing/data/datasources/tflite_embedding_datasource.dart';
import '../../data/datasources/objectbox_search_datasource.dart';
import '../bloc/search_bloc.dart';
import '../widgets/search_result_tile.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with SingleTickerProviderStateMixin {
  late final SearchBloc _bloc;
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnim;
  final TextEditingController _textCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  // Curated AI search suggestions
  static const _suggestions = [
    '🌅 beach sunset',
    '🐶 dog',
    '📄 documents',
    '🎂 birthday',
    '🌃 night city',
    '🍕 food',
    '🏔️ mountains',
    '👨‍👩‍👧 family',
  ];

  @override
  void initState() {
    super.initState();
    final embedding = TfliteEmbeddingDatasource();
    _bloc = SearchBloc(ObjectBoxSearchDatasource(embedding));

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..forward();
    _fadeAnim = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);

    // Auto-focus search field
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _bloc.close();
    _fadeController.dispose();
    _textCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _bloc,
      child: FadeTransition(
        opacity: _fadeAnim,
        child: Scaffold(
          backgroundColor: AppColors.background,
          appBar: _buildSearchBar(),
          body: BlocBuilder<SearchBloc, SearchState>(
            builder: (context, state) {
              if (state is SearchInitial) return _buildSuggestions();
              if (state is SearchLoading) return _buildLoading();
              if (state is SearchResults) return _buildResults(state);
              if (state is SearchEmpty) return _buildEmpty(state.query);
              if (state is SearchError) return _buildError(state.message);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildSearchBar() {
    return AppBar(
      backgroundColor: AppColors.background,
      leadingWidth: 52,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        color: AppColors.textSecondary,
        onPressed: () => context.pop(),
      ),
      title: TextField(
        controller: _textCtrl,
        focusNode: _focusNode,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          hintText: 'Search your photos with AI…',
          hintStyle: const TextStyle(color: AppColors.textTertiary, fontSize: 16),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          fillColor: Colors.transparent,
          filled: false,
          suffixIcon: _textCtrl.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded,
                      color: AppColors.textSecondary, size: 20),
                  onPressed: () {
                    _textCtrl.clear();
                    _bloc.add(SearchCleared());
                    setState(() {});
                  },
                )
              : const Icon(Icons.auto_awesome_rounded,
                  color: AppColors.accent, size: 20),
        ),
        onChanged: (q) {
          setState(() {}); // refresh clear button
          _bloc.add(SearchQueryChanged(q));
        },
        onSubmitted: (q) => _bloc.add(SearchQueryChanged(q)),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: AppColors.surfaceBorder),
      ),
    );
  }

  Widget _buildSuggestions() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.auto_awesome_rounded,
                color: AppColors.accent, size: 16),
            const SizedBox(width: 8),
            Text('Try searching for…',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
          ]),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _suggestions.map((s) {
              final label = s.replaceAll(RegExp(r'^\S+\s'), '');
              return GestureDetector(
                onTap: () {
                  _textCtrl.text = label;
                  _bloc.add(SearchQueryChanged(label));
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.surfaceBorder),
                  ),
                  child: Text(s,
                      style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500)),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
                color: AppColors.accent, strokeWidth: 2.5),
          ),
          SizedBox(height: 14),
          Text('Searching with AI…',
              style: TextStyle(
                  color: AppColors.textSecondary, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildResults(SearchResults state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              Text(
                '${state.photos.length} results',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.accentGlow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(children: [
                  const Icon(Icons.auto_awesome_rounded,
                      color: AppColors.accent, size: 12),
                  const SizedBox(width: 4),
                  Text('"${state.query}"',
                      style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w600)),
                ]),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            physics: const BouncingScrollPhysics(),
            gridDelegate:
                const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 3,
              mainAxisSpacing: 3,
            ),
            itemCount: state.photos.length,
            itemBuilder: (context, i) => SearchResultTile(
              photo: state.photos[i],
              onTap: () => context.pushNamed(
                'viewer',
                pathParameters: {'id': state.photos[i].assetId},
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty(String query) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_search_rounded,
                size: 72, color: AppColors.textTertiary),
            const SizedBox(height: 20),
            Text(
              'No photos found for\n"$query"',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Try a different description, or make sure\nyour library has been indexed.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(String message) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 48, color: AppColors.error),
          const SizedBox(height: 12),
          Text(message,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 14)),
        ],
      ),
    );
  }
}
