import 'dart:convert';
import 'package:drift/drift.dart';
import 'repositories.dart';

/// A small reference to another record (id + text to show).
class LinkRef {
  LinkRef(this.id, this.label, [this.sub, this.url, this.children = const []]);
  final String id, label;
  final String? sub, url;
  /// Nested items (e.g. the projects under a site).
  final List<LinkRef> children;
}

/// One account with everything around it, for the organised lists:
/// main = the account itself, sub = its projects / resources.
class AccountOverview {
  AccountOverview({required this.id, required this.name, this.username, this.profileUrl,
      required this.platformId, required this.platform, this.identityId, this.identityName,
      this.emails = const [], this.projects = const [], this.resources = const []});
  final String id, name, platformId, platform;
  final String? username, profileUrl, identityId, identityName;
  final List<LinkRef> emails, projects, resources;
}

class EmailOverview {
  EmailOverview({required this.id, required this.address, this.label, this.accounts = const []});
  final String id, address;
  final String? label;
  /// label = account name, sub = platform name, id = account id, url = profile url.
  final List<LinkRef> accounts;
}

class ProjectOverview {
  ProjectOverview({required this.id, required this.name, required this.status,
      this.accounts = const [], this.resources = const []});
  final String id, name, status;
  /// label = account name, sub = platform name, id = account id, url = profile url.
  final List<LinkRef> accounts;
  /// label = resource name, sub = type, url = its address.
  final List<LinkRef> resources;
}

List<LinkRef> _refs(Object? json) {
  final v = json is String ? (json.isEmpty ? null : jsonDecode(json)) : json;
  if (v is! List) return const [];
  return [
    for (final m in v)
      if (m is Map && m['id'] != null)
        LinkRef(m['id'].toString(), (m['label'] ?? '').toString(), m['sub']?.toString(),
            m['url']?.toString(), _refs(m['children']))
  ];
}

// First link stored on a project (its `links` column is a JSON list of {label, url}); NULL if none/invalid.
const _projUrl = "CASE WHEN json_valid(pr.links) THEN json_extract(pr.links, '\$[0].url') END";

extension OverviewQueries on AtlasRepo {
  Stream<List<AccountOverview>> watchAccountOverview() => db.customSelect(
        'SELECT a.id, a.display_name, a.username, a.profile_url, a.platform_id, p.name AS platform, '
        'a.identity_id, i.name AS identity_name, '
        "(SELECT json_group_array(json_object('id', e.id, 'label', e.address, 'sub', ae.role)) "
        ' FROM account_emails ae JOIN emails e ON e.id = ae.email_id '
        ' WHERE ae.account_id = a.id AND ae.deleted_at IS NULL AND e.deleted_at IS NULL) AS emails, '
        "(SELECT json_group_array(json_object('id', pr.id, 'label', pr.name, 'sub', pa.role, 'url', $_projUrl)) "
        ' FROM project_accounts pa JOIN projects pr ON pr.id = pa.project_id '
        ' WHERE pa.account_id = a.id AND pa.deleted_at IS NULL AND pr.deleted_at IS NULL) AS projects, '
        "(SELECT json_group_array(json_object('id', r.id, 'label', r.name, 'sub', r.type, 'url', r.url)) "
        ' FROM resources r WHERE r.managing_account_id = a.id AND r.deleted_at IS NULL) AS resources '
        'FROM accounts a JOIN platforms p ON p.id = a.platform_id '
        'LEFT JOIN identities i ON i.id = a.identity_id '
        'WHERE a.deleted_at IS NULL '
        'ORDER BY p.name COLLATE NOCASE, a.display_name COLLATE NOCASE',
        readsFrom: {db.accounts, db.platforms, db.identities, db.accountEmails, db.emails,
          db.projectAccounts, db.projects, db.resources},
      ).watch().map((rows) => [
            for (final r in rows)
              AccountOverview(
                id: r.read<String>('id'),
                name: r.read<String>('display_name'),
                username: r.readNullable<String>('username'),
                profileUrl: r.readNullable<String>('profile_url'),
                platformId: r.read<String>('platform_id'),
                platform: r.read<String>('platform'),
                identityId: r.readNullable<String>('identity_id'),
                identityName: r.readNullable<String>('identity_name'),
                emails: _refs(r.readNullable<String>('emails')),
                projects: _refs(r.readNullable<String>('projects')),
                resources: _refs(r.readNullable<String>('resources')),
              )
          ]);

  Stream<List<EmailOverview>> watchEmailOverview() => db.customSelect(
        'SELECT e.id, e.address, e.label, '
        "(SELECT json_group_array(json_object('id', a.id, 'label', a.display_name, 'sub', p.name, 'url', a.profile_url, "
        "'children', json((SELECT json_group_array(json_object('id', pr.id, 'label', pr.name, 'url', $_projUrl)) "
        ' FROM project_accounts pa JOIN projects pr ON pr.id = pa.project_id '
        ' WHERE pa.account_id = a.id AND pa.deleted_at IS NULL AND pr.deleted_at IS NULL)))) '
        ' FROM account_emails ae JOIN accounts a ON a.id = ae.account_id '
        ' JOIN platforms p ON p.id = a.platform_id '
        ' WHERE ae.email_id = e.id AND ae.deleted_at IS NULL AND a.deleted_at IS NULL) AS accounts '
        'FROM emails e WHERE e.deleted_at IS NULL ORDER BY e.address_normalized',
        readsFrom: {db.emails, db.accountEmails, db.accounts, db.platforms, db.projectAccounts, db.projects},
      ).watch().map((rows) => [
            for (final r in rows)
              EmailOverview(
                id: r.read<String>('id'),
                address: r.read<String>('address'),
                label: r.readNullable<String>('label'),
                accounts: _refs(r.readNullable<String>('accounts')),
              )
          ]);

  Stream<List<ProjectOverview>> watchProjectOverview() => db.customSelect(
        'SELECT pr.id, pr.name, pr.status, '
        "(SELECT json_group_array(json_object('id', a.id, 'label', a.display_name, 'sub', p.name, 'url', a.profile_url)) "
        ' FROM project_accounts pa JOIN accounts a ON a.id = pa.account_id '
        ' JOIN platforms p ON p.id = a.platform_id '
        ' WHERE pa.project_id = pr.id AND pa.deleted_at IS NULL AND a.deleted_at IS NULL) AS accounts, '
        "(SELECT json_group_array(json_object('id', r.id, 'label', r.name, 'sub', r.type, 'url', r.url)) "
        ' FROM project_resources prr JOIN resources r ON r.id = prr.resource_id '
        ' WHERE prr.project_id = pr.id AND prr.deleted_at IS NULL AND r.deleted_at IS NULL) AS resources '
        'FROM projects pr WHERE pr.deleted_at IS NULL ORDER BY pr.name COLLATE NOCASE',
        readsFrom: {db.projects, db.projectAccounts, db.accounts, db.platforms,
          db.projectResources, db.resources},
      ).watch().map((rows) => [
            for (final r in rows)
              ProjectOverview(
                id: r.read<String>('id'),
                name: r.read<String>('name'),
                status: r.read<String>('status'),
                accounts: _refs(r.readNullable<String>('accounts')),
                resources: _refs(r.readNullable<String>('resources')),
              )
          ]);
}
