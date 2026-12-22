import 'package:cupertino_ui/cupertino_ui.dart';

import 'screens/home_screen.dart';
import 'services/study_progress_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VocabMiniApp());
}

class VocabMiniApp extends StatelessWidget {
  const VocabMiniApp({super.key, this.store});

  final StudyProgressStore? store;

  @override
  Widget build(BuildContext context) {
    return CupertinoApp(
      title: 'Vocab Mini',
      debugShowCheckedModeBanner: false,
      theme: const CupertinoThemeData(primaryColor: CupertinoColors.systemBlue),
      home: HomeScreen(store: store ?? StudyProgressStore()),
    );
  }
}
