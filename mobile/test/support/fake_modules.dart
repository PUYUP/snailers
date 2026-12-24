import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';

class MockModulesClient extends Mock implements ModulesClient {}

/// The server's hobby list: journaling open, the rest coming soon; [hidden] taken off home.
MockModulesClient fakeModules({Set<String> hidden = const {}}) {
  final api = MockModulesClient();
  final hiddenNow = {...hidden};
  List<Module> list() => [
    for (final (slug, name) in const [
      ('journaling', 'Journaling'),
      ('stop_motion', 'Stop motion'),
      ('spot_post', 'Spot post'),
      ('bonsai', 'Bonsai'),
      ('fishing', 'Fishing'),
    ])
      Module.fromJson({
        'slug': slug,
        'name': name,
        'status': slug == 'journaling' ? 'available' : 'coming_soon',
        'hidden': hiddenNow.contains(slug),
      }),
  ];
  when(api.modulesList).thenAnswer((_) async => list());
  when(
    () => api.modulesPartialUpdate(
      slug: any(named: 'slug'),
      body: any(named: 'body'),
    ),
  ).thenAnswer((invocation) async {
    final slug = invocation.namedArguments[#slug] as String;
    final body = invocation.namedArguments[#body] as PatchedModuleUpdateRequest;
    body.hidden! ? hiddenNow.add(slug) : hiddenNow.remove(slug);
    return list().firstWhere((module) => module.slug.toJson() == slug);
  });
  return api;
}
