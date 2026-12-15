import 'dart:convert';

import '../protocol/wire.dart';

class TemplatePage {
  TemplatePage.fromJson(Json json)
    : items = rows(json, 'items', TemplateSummary.fromJson),
      page = field<int>(json, 'page'),
      pageSize = field<int>(json, 'pageSize'),
      total = field<int>(json, 'total');

  final List<TemplateSummary> items;
  final int page;
  final int pageSize;
  final int total;
}

class TemplateSummary {
  TemplateSummary.fromJson(Json json)
    : id = string(json, 'id'),
      name = string(json, 'name'),
      description = string(json, 'description'),
      category = switch (json['category']) {
        final String value when value.trim().isNotEmpty => value.trim(),
        _ => null,
      },
      platforms = List<String>.from(field<List>(json, 'platforms')),
      schedule = string(json, 'suggestedSchedule'),
      scope = string(json, 'actionScope');

  final String id;
  final String name;
  final String description;
  final String? category;
  final List<String> platforms;
  final String schedule;
  final String scope;

  String get summary => '${platforms.join(" / ")} · $schedule · $scope';
}

class TemplateSection {
  TemplateSection.group(Json json)
    : label = string(json, 'label'),
      items = rows(json, 'inputs', (input) {
        final options = List<String>.from(input['options'] as List? ?? const []);
        return [
          string(input, 'label'),
          if (options.isNotEmpty) options.join(' / '),
          if (input['description'] case final String description) description,
        ].join(' · ');
      });

  TemplateSection.preset(Json json)
    : label = string(json, 'label'),
      items = List<String>.from(field<List>(json, 'modules'));

  final String label;
  final List<String> items;
}

enum TemplateEnvironment {
  browser('browser'),
  optionalPage('optional-page'),
  requiredPage('required-page');

  const TemplateEnvironment(this.wire);
  final String wire;
}

class AutomationTemplate extends TemplateSummary {
  AutomationTemplate.fromJson(super.json)
    : groups = rows(json, 'groups', TemplateSection.group),
      presets = rows(json, 'presets', TemplateSection.preset),
      configuration = jsonEncode({'presets': json['presets'], 'groups': json['groups']}),
      setup = string(json, 'setupInstruction'),
      environment = TemplateEnvironment.values.firstWhere((value) => value.wire == json['environment']),
      steps = List<String>.from(field<List>(json, 'steps')),
      prerequisites = List<String>.from(field<List>(json, 'prerequisites')),
      outputs = List<String>.from(field<List>(json, 'outputs')),
      instruction = string(json, 'taskInstruction'),
      super.fromJson();

  final List<TemplateSection> groups;
  final List<TemplateSection> presets;
  final String configuration;
  final String setup;
  final TemplateEnvironment environment;
  final List<String> steps;
  final List<String> prerequisites;
  final List<String> outputs;
  final String instruction;

  String prompt(String language, {List<Json>? browsers}) => [
    'Help me set up "$name". Reply and report in $language.',
    setup,
    'Browser snapshot: ${jsonEncode(browsers).replaceAll('<', r'\u003c')}',
    'Use ask_user_question and plain text on my phone. Present choices and defaults in short steps.',
    'Scheduled execution environment: ${environment.wire}. Defer all browser and page access until the scheduled run.',
    'Run prerequisites: ${prerequisites.join(" ")}',
    'Editable configuration: $configuration',
    'Suggest $schedule in the desktop time zone and allow changes.',
    'Recurring work ($scope): $instruction',
    'Deliver in the task session: ${outputs.join(" ")}',
  ].join('\n');
}
