/// Pure Dart proxy subscriptions, share links, relay diagnostics and routing.
///
/// Share links returned by `UriNodeParser.encodeShareUri` contain credentials.
/// Keep them out of logs and persist only non-secret `ProxyNode.toJson` metadata.
library;

export 'src/drivers/proxy_core_driver.dart';
export 'src/drivers/singbox_config_builder.dart';
export 'src/drivers/system_proxy_resolver.dart';
export 'src/engine/live_node_selector.dart';
export 'src/engine/node_scorer.dart';
export 'src/engine/site_routing_defaults.dart';
export 'src/models/proxy_node.dart';
export 'src/parsers/clash_yaml_parser.dart';
export 'src/parsers/node_region_classifier.dart';
export 'src/parsers/singbox_json_parser.dart';
export 'src/parsers/subscription_fetcher.dart';
export 'src/parsers/subscription_parser.dart';
export 'src/parsers/uri_node_parser.dart';
