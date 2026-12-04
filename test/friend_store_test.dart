import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/friend_models.dart';
import 'package:runnery_new/friends/data/friend_store.dart';

import 'support/fake_friend_backend.dart';

void main() {
  const minji = PublicProfile(uid: 'u1', name: '김민지', id: 'minji_run');
  const haeun = PublicProfile(uid: 'u2', name: '박하은', id: 'haeun_run');
  const kim = PublicProfile(uid: 'u3', name: '김하은', id: 'kim_haeun');

  late FakeFriendBackend server;
  FriendStore storeFor(PublicProfile me) =>
      FriendStore(backend: server, me: () => me);

  setUp(() => server = FakeFriendBackend());

  test('검색어는 닉네임 앞부분(소문자)만이고 이름은 넣지 않아요', () {
    final words = searchKeywords('Haeun_Run');
    expect(words, containsAll(['h', 'haeun', 'haeun_run']));
    expect(words, isNot(contains('run')));
    expect(words, isNot(contains('Haeun')));
    expect(searchKeywords('달리는하은'), ['달', '달리', '달리는', '달리는하', '달리는하은']);
  });

  test('한글 닉네임과 대소문자 섞인 닉네임도 앞부분으로 찾아요', () async {
    const korean = PublicProfile(uid: 'k1', name: '달리는하은', id: '달리는하은');
    const mixed = PublicProfile(uid: 'k2', name: 'RunKing', id: 'RunKing');
    server.profilesByUid
      ..[korean.uid] = korean
      ..[mixed.uid] = mixed;
    final store = storeFor(minji);
    expect(await store.search('달리'), [korean]);
    expect(await store.search('run'), [mixed]);
    expect(await store.search('RUNK'), [mixed]);
    // 닉네임에 쓸 수 없는 글자(자음만, 기호)로는 아무도 안 나와요.
    expect(await store.search('ㄷ'), isEmpty);
    expect(await store.search('run!'), isEmpty);
  });

  test('refresh publishes my profile so others can find me', () async {
    await storeFor(haeun).refresh();
    await storeFor(kim).refresh();
    expect(await storeFor(minji).search('haeun'), [haeun]);
    expect(await storeFor(minji).search('@KIM'), [kim]);
    expect(await storeFor(minji).search('  '), isEmpty);
  });

  test('닉네임 앞부분으로만 찾고, 이름으로는 찾지 않아요', () async {
    const qwer = PublicProfile(uid: 'q1', name: '가', id: 'qwer');
    const qwet = PublicProfile(uid: 'q2', name: '나', id: 'qwet');
    server.profilesByUid
      ..[qwer.uid] = qwer
      ..[qwet.uid] = qwet;
    final store = storeFor(minji);
    expect(await store.search('qwe'), [qwer, qwet]);
    expect(await store.search('qwer'), [qwer]);
    // 닉네임 중간 글자나 이름으로는 안 나와요.
    expect(await store.search('wer'), isEmpty);
    expect(await store.search('가'), isEmpty);
  });

  test('검색 결과는 닉네임 순서로 5명까지만 보여요', () async {
    for (var i = 1; i <= 8; i++) {
      server.profilesByUid['r$i'] = PublicProfile(
        uid: 'r$i',
        name: '러너$i',
        id: 'runner_$i',
      );
    }
    final found = await storeFor(minji).search('runner');
    expect(found.map((p) => p.id), [
      'runner_1',
      'runner_2',
      'runner_3',
      'runner_4',
      'runner_5',
    ]);
  });

  test('request, accept and remove keep both sides in sync', () async {
    final a = storeFor(minji), b = storeFor(haeun);
    await a.refresh();
    await b.refresh();

    await a.sendRequest(haeun);
    expect(a.relation(haeun.uid), FriendRelation.requested);

    await b.refresh();
    expect(b.incoming, [minji]);
    expect(b.relation(minji.uid), FriendRelation.incoming);

    await b.accept(minji);
    expect(b.friends, [minji]);
    expect(b.incoming, isEmpty);

    await a.refresh();
    expect(a.friends, [haeun]);
    expect(a.relation(haeun.uid), FriendRelation.friend);
    expect(a.relation(minji.uid), FriendRelation.me);

    await b.remove(minji.uid);
    await a.refresh();
    expect(a.friends, isEmpty);
    expect(b.friends, isEmpty);
  });

  test('requesting someone who already asked me accepts at once', () async {
    final a = storeFor(minji), b = storeFor(haeun);
    await a.refresh();
    await b.refresh();
    await a.sendRequest(haeun);
    await b.refresh();
    await b.sendRequest(minji);
    expect(b.friends, [minji]);
    expect(server.requests, isEmpty);
  });

  test('decline and cancel remove the request', () async {
    final a = storeFor(minji), b = storeFor(haeun);
    await a.refresh();
    await b.refresh();
    await a.sendRequest(haeun);
    await a.cancelRequest(haeun.uid);
    expect(a.relation(haeun.uid), FriendRelation.none);
    await b.refresh();
    expect(b.incoming, isEmpty);

    await a.sendRequest(haeun);
    await b.refresh();
    await b.decline(minji);
    expect(b.incoming, isEmpty);
    expect(server.requests, isEmpty);
  });

  test('offline refresh keeps an error message instead of crashing', () async {
    final a = storeFor(minji);
    server.offline = true;
    await a.refresh();
    expect(a.error, '인터넷 연결을 확인해주세요');
    expect(a.loading, isFalse);
    expect(() => a.sendRequest(haeun), throwsA(isA<FriendException>()));
  });

  test('logged out store does nothing', () async {
    final store = FriendStore(backend: server, me: () => null);
    await store.refresh();
    expect(store.friends, isEmpty);
    expect(server.profilesByUid, isEmpty);
  });
}
