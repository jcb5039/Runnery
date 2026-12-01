import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../design_system/app_colors.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/app_spacing.dart';
import '../../design_system/inline_notice.dart';

import '../data/crew_store.dart';
import '../data/friend_store.dart';
import '../list/friend_list_page.dart';
import '../widgets/friend_widgets.dart';

/// 18 친구 추가(수정본): 아이디 앞부분으로 찾아(최대 5명, 이름 검색은 하지 않기로 함 — MEMORY.md) 친구 요청을 보내고, 받은 요청을 수락·거절합니다.
/// 내 친구 바로가기, 같은 크루인데 아직 친구가 아닌 '알 수도 있는 사람', 내 아이디 복사도 있습니다.
class FriendAddPage extends StatefulWidget {
  const FriendAddPage({super.key, this.store, this.crew});

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final FriendStore? store;

  /// '알 수도 있는 사람'을 찾을 크루 저장소. 없으면 앱 전체 저장소를 씁니다.
  final CrewStore? crew;

  @override
  State<FriendAddPage> createState() => _FriendAddPageState();
}

class _FriendAddPageState extends State<FriendAddPage> {
  FriendStore get _store => widget.store ?? FriendStore.instance;
  CrewStore get _crew => widget.crew ?? CrewStore.instance;

  /// 아이디를 복사했는지('복사했어요' 표시).
  bool _copied = false;

  final _query = TextEditingController();
  Timer? _debounce;
  String _searched = '';
  List<PublicProfile>? _results;
  bool _searching = false;
  String? _searchError;

  /// 받은 요청은 수락·거절해도 이 화면을 나갈 때까지 줄을 남겨 결과를 보여 줍니다.
  final List<PublicProfile> _requests = [];
  final Map<String, bool> _answered = {};

  /// 서버에 보내는 중인 사람. 그동안 버튼을 막습니다.
  final Set<String> _busy = {};

  /// 실패하면 그 사람 줄 바로 아래에 빨간 글씨로 알립니다('search:uid', 'request:uid').
  final _notices = Notices();

  @override
  void initState() {
    super.initState();
    _store.addListener(_syncRequests);
    _syncRequests();
    unawaited(_store.refresh());
    // 크루원 이름·아이디를 알아야 '알 수도 있는 사람'에 보여 줄 수 있습니다.
    final members = {for (final c in _crew.crews) ...c.members};
    if (members.isNotEmpty) unawaited(_loadCrewPeople(members));
  }

  Future<void> _loadCrewPeople(Set<String> members) async {
    try {
      await _crew.loadPeople(members);
      if (mounted) setState(() {});
    } on Exception {
      // 못 불러오면 알 수도 있는 사람만 비어 있습니다.
    }
  }

  /// 같은 크루인데 아직 친구가 아니고 요청도 주고받지 않은 사람(최대 5명). 크루 이름과 함께.
  List<(PublicProfile, String)> _suggestions() {
    final out = <(PublicProfile, String)>[];
    final seen = <String>{};
    final blocked = {for (final p in _store.blocked) p.uid};
    for (final crew in _crew.crews) {
      for (final uid in crew.members) {
        if (seen.contains(uid) || blocked.contains(uid)) continue;
        final rel = _store.relation(uid);
        if (rel != FriendRelation.none && rel != FriendRelation.requested) {
          continue;
        }
        final person = _crew.person(uid);
        if (person == null) continue;
        seen.add(uid);
        out.add((person, crew.name));
        if (out.length >= 5) return out;
      }
    }
    return out;
  }

  Future<void> _copyId() async {
    final id = _store.me?.id;
    if (id == null) return;
    await Clipboard.setData(
      ClipboardData(text: '러너리에서 나를 친구로 추가해 주세요. 내 아이디: @$id'),
    );
    if (mounted) setState(() => _copied = true);
  }

  void _openFriends() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FriendListPage(store: widget.store),
    ),
  );

  @override
  void dispose() {
    _store.removeListener(_syncRequests);
    _debounce?.cancel();
    _query.dispose();
    _notices.dispose();
    super.dispose();
  }

  void _syncRequests() {
    final fresh = _store.incoming.where(
      (p) => !_requests.any((r) => r.uid == p.uid),
    );
    if (fresh.isEmpty) return;
    setState(() => _requests.addAll(fresh));
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    setState(() {});
    if (text.trim().isEmpty) {
      setState(() {
        _searched = '';
        _results = null;
        _searchError = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(text));
  }

  Future<void> _search(String text) async {
    setState(() => _searching = true);
    try {
      final found = await _store.search(text);
      if (!mounted || _query.text != text) return;
      setState(() {
        _searched = text;
        _results = found;
        _searchError = null;
      });
    } on FriendException catch (e) {
      if (!mounted || _query.text != text) return;
      setState(() {
        _searched = text;
        _results = null;
        _searchError = e.message;
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _clear() {
    _query.clear();
    _onChanged('');
  }

  /// 서버 작업을 하는 동안 그 사람의 버튼을 막고, 실패하면 이유를 알려 줍니다.
  /// [at]은 누른 줄이 있는 곳('search' 검색 결과, 'request' 받은 요청)입니다.
  Future<void> _act(
    String uid,
    Future<void> Function() task, {
    required String at,
  }) async {
    if (_busy.contains(uid)) return;
    setState(() => _busy.add(uid));
    _notices.clear('$at:$uid');
    try {
      await task();
    } on FriendException catch (e) {
      if (mounted) _notices.show('$at:$uid', e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(uid));
    }
  }

  Future<void> _accept(PublicProfile person, {required String at}) =>
      _act(person.uid, () async {
        await _store.accept(person);
        _answered[person.uid] = true;
      }, at: at);

  Future<void> _decline(PublicProfile person) => _act(person.uid, () async {
    await _store.decline(person);
    _answered[person.uid] = false;
  }, at: 'request');

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: friendAppBar(context, '친구 추가'),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenHorizontal,
            AppSpacing.space4,
            AppSpacing.screenHorizontal,
            AppSpacing.space6,
          ),
          children: [
            Text(
              '아이디로 찾기',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            _searchField(),
            if (_query.text.trim().isNotEmpty) ..._searchSection(),
            const SizedBox(height: 20),
            _myFriends(),
            const SizedBox(height: 30),
            ..._requestSection(),
            ..._suggestionSection(),
            const SizedBox(height: 28),
            _inviteCard(),
            const SizedBox(height: 14),
            Text(
              '친구가 되면 서로의 러닝 기록을 볼 수 있어요',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.45,
                color: AppColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _searchField() => TextField(
    controller: _query,
    onChanged: _onChanged,
    textInputAction: TextInputAction.search,
    onSubmitted: (text) {
      _debounce?.cancel();
      if (text.trim().isNotEmpty) _search(text);
    },
    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
    cursorColor: AppColors.textPrimary,
    decoration: InputDecoration(
      hintText: '아이디',
      hintStyle: TextStyle(color: AppColors.textTertiary),
      prefixIcon: Icon(Icons.search, color: AppColors.textSecondary),
      prefixIconConstraints: const BoxConstraints(minWidth: 34),
      suffixIcon: _query.text.isEmpty
          ? null
          : IconButton(
              tooltip: '검색어 지우기',
              icon: Icon(Icons.cancel, size: 18, color: AppColors.textTertiary),
              onPressed: _clear,
            ),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.borderControl),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.textPrimary),
      ),
    ),
  );

  List<Widget> _searchSection() {
    final results = _results;
    return [
      const SizedBox(height: 28),
      FriendSectionHeader(
        title: '검색 결과',
        meta: results == null ? null : '${results.length}명',
      ),
      const SizedBox(height: 6),
      if (_searchError case final error?)
        _note(error)
      else if (results == null || (_searching && _searched != _query.text))
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        )
      else if (results.isEmpty)
        _note('찾는 친구가 없어요. 아이디를 다시 확인해 주세요')
      else
        for (final (i, person) in results.indexed) ...[
          FriendRow(
            person: person,
            divider: i > 0,
            trailing: _searchAction(person),
          ),
          NoticeSlot(notices: _notices, id: 'search:${person.uid}'),
        ],
    ];
  }

  Widget _searchAction(PublicProfile person, {String at = 'search'}) {
    final busy = _busy.contains(person.uid);
    return switch (_store.relation(person.uid)) {
      FriendRelation.me => Text(
        '나',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textTertiary,
        ),
      ),
      FriendRelation.friend => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check, size: 16, color: AppColors.textTertiary),
          SizedBox(width: 4),
          Text(
            '친구예요',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
      FriendRelation.requested => FriendPillButton(
        label: '요청됨',
        filled: false,
        semanticLabel: '${person.name} 님에게 보낸 요청 취소',
        onPressed: busy
            ? null
            : () => _act(
                person.uid,
                () => _store.cancelRequest(person.uid),
                at: at,
              ),
      ),
      FriendRelation.incoming => FriendPillButton(
        label: '수락',
        semanticLabel: '${person.name} 님 요청 수락',
        onPressed: busy ? null : () => _accept(person, at: at),
      ),
      FriendRelation.none => FriendPillButton(
        label: '친구 요청',
        semanticLabel: '${person.name} 님에게 친구 요청',
        onPressed: busy
            ? null
            : () => _act(person.uid, () => _store.sendRequest(person), at: at),
      ),
    };
  }

  List<Widget> _requestSection() {
    final waiting = _requests
        .where((p) => !_answered.containsKey(p.uid))
        .length;
    return [
      FriendSectionHeader(
        title: '받은 친구 요청',
        meta: _requests.isEmpty
            ? null
            : waiting > 0
            ? '$waiting개'
            : '모두 확인했어요',
      ),
      const SizedBox(height: 6),
      if (_requests.isEmpty)
        _note(_store.loading ? '불러오는 중이에요' : _store.error ?? '받은 친구 요청이 없어요')
      else
        for (final (i, person) in _requests.indexed) ...[
          FriendRow(
            person: person,
            divider: i > 0,
            trailing: _requestAction(person),
          ),
          NoticeSlot(notices: _notices, id: 'request:${person.uid}'),
        ],
    ];
  }

  Widget _requestAction(PublicProfile person) {
    if (_answered[person.uid] case final accepted?) {
      return accepted
          ? Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: AppColors.textPrimary,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check, size: 12, color: AppColors.background),
                  SizedBox(width: 4),
                  Text(
                    '친구가 됐어요',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.background,
                    ),
                  ),
                ],
              ),
            )
          : Text(
              '거절했어요',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.textTertiary,
              ),
            );
    }
    final busy = _busy.contains(person.uid);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FriendPillButton(
          label: '거절',
          filled: false,
          semanticLabel: '${person.name} 님 요청 거절',
          onPressed: busy ? null : () => _decline(person),
        ),
        const SizedBox(width: 6),
        FriendPillButton(
          label: '수락',
          semanticLabel: '${person.name} 님 요청 수락',
          onPressed: busy ? null : () => _accept(person, at: 'request'),
        ),
      ],
    );
  }

  /// '내 친구 5명 >' 바로가기(테두리 카드, 모서리 16).
  Widget _myFriends() => Semantics(
    button: true,
    label: '내 친구 ${_store.friends.length}명 보기',
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openFriends,
      child: Container(
        height: 56,
        padding: const EdgeInsets.only(left: 16, right: 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.divider),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Text(
              '내 친구',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1,
                letterSpacing: -0.22,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${_store.friends.length}명',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1,
                color: AppColors.textTertiary,
              ),
            ),
            const Spacer(),
            FriendIcon(
              FriendIconKind.chevronRight,
              size: 18,
              color: AppColors.textTertiary,
              strokeWidth: 1.5,
            ),
          ],
        ),
      ),
    ),
  );

  /// 알 수도 있는 사람: 같은 크루원 중 아직 친구가 아닌 사람. 없으면 칸을 그리지 않습니다.
  List<Widget> _suggestionSection() {
    final people = _suggestions();
    if (people.isEmpty) return const [];
    return [
      const SizedBox(height: 30),
      const FriendSectionHeader(title: '알 수도 있는 사람', meta: '크루'),
      const SizedBox(height: 6),
      for (final (i, (person, crewName)) in people.indexed) ...[
        FriendRow(
          person: person,
          divider: i > 0,
          subtitle: '@${person.id} · $crewName 크루원',
          trailing: _searchAction(person, at: 'suggest'),
        ),
        NoticeSlot(notices: _notices, id: 'suggest:${person.uid}'),
      ],
    ];
  }

  /// 아이디로 초대하기: 내 아이디를 알려 줄 글을 복사합니다.
  Widget _inviteCard() {
    final id = _store.me?.id ?? '';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '아이디로 초대하기',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    letterSpacing: -0.22,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '내 아이디 @$id 를 알려 주세요',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_copied)
            Container(
              height: 24,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.textPrimary,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                '복사했어요',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: AppColors.background,
                ),
              ),
            )
          else
            FriendPillButton(
              label: '아이디 복사',
              filled: false,
              onPressed: id.isEmpty ? null : _copyId,
            ),
        ],
      ),
    );
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
    ),
  );
}
