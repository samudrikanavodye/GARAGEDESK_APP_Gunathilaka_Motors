import 'core/session.dart';
import 'data/local_db.dart';
import 'data/store.dart';

/// The one session and store the whole app shares.
final Session session = Session();
final Store store = Store(LocalDb(), session);
