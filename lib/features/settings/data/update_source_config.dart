/// Single configuration point for the app's update backend.
/// Change [latestUpdateEndpoint] (and response parser in [HttpUpdateRepository])
/// to migrate to any custom server without touching the UI or domain layers.
class UpdateSourceConfig {
  const UpdateSourceConfig._();

  static const String latestUpdateEndpoint =
      'https://api.github.com/repos/samirhaysam700-ai/ward-cut/releases/latest';

  static const Duration requestTimeout = Duration(seconds: 20);
}
