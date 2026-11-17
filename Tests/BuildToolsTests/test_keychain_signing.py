import copy
import datetime
import importlib.util
import unittest
from pathlib import Path

module_spec = importlib.util.spec_from_file_location(
    'keychain', Path(__file__).resolve().parents[2] / 'Scripts/configure-keychain.py')
keychain = importlib.util.module_from_spec(module_spec)
module_spec.loader.exec_module(keychain)


class KeychainSigningTests(unittest.TestCase):
    def setUp(self):
        self.team = 'TESTTEAM01'
        self.bundle = 'test.synthetic.app'
        self.certificate = b'synthetic certificate bytes, not a real certificate'
        self.now = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        self.profile = {
            'ExpirationDate': datetime.datetime(2027, 1, 1), 'Platform': ['OSX'],
            'TeamIdentifier': [self.team], 'DeveloperCertificates': [self.certificate],
            'ApplicationIdentifierPrefix': [self.team],
            'Entitlements': {'com.apple.application-identifier': self.team + '.*',
                             'com.apple.developer.team-identifier': self.team,
                             'keychain-access-groups': [self.team + '.*'],
                             'com.apple.security.network.client': True, 'get-task-allow': True}}

    def derive(self, profile):
        return keychain.profile_entitlements(profile, self.bundle, self.team, self.certificate, self.now)

    def test_only_scoped_permissions_are_derived_from_authorized_profile(self):
        result = self.derive(self.profile)
        self.assertEqual(result, {**keychain.BASE,
            'com.apple.application-identifier': self.team + '.' + self.bundle,
            'com.apple.developer.team-identifier': self.team,
            'keychain-access-groups': [self.team + '.' + self.bundle]})
        self.assertNotIn('com.apple.security.network.client', result)
        self.assertNotIn('get-task-allow', result)

    def test_expired_wrong_platform_team_or_certificate_rejected(self):
        for field, value in [('ExpirationDate', datetime.datetime(2025, 1, 1)),
                             ('Platform', ['iOS']), ('TeamIdentifier', ['OTHERTEAM0']),
                             ('DeveloperCertificates', [b'not the signer'])]:
            profile = copy.deepcopy(self.profile)
            profile[field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.derive(profile)

    def test_other_apps_and_shared_or_unauthorized_groups_rejected(self):
        for field, value in [('com.apple.application-identifier', self.team + '.another.app'),
                             ('keychain-access-groups', [self.team + '.shared']),
                             ('keychain-access-groups', []),
                             ('com.apple.developer.team-identifier', 'OTHERTEAM0')]:
            profile = copy.deepcopy(self.profile)
            profile['Entitlements'][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.derive(profile)

    def test_explicit_app_and_historical_prefix_are_supported(self):
        self.profile['ApplicationIdentifierPrefix'] = ['OLDPREFIX0']
        self.profile['Entitlements']['com.apple.application-identifier'] = 'OLDPREFIX0.' + self.bundle
        self.profile['Entitlements']['keychain-access-groups'] = ['OLDPREFIX0.*']
        result = self.derive(self.profile)
        self.assertEqual(result['keychain-access-groups'], ['OLDPREFIX0.' + self.bundle])
        self.assertEqual(result['com.apple.developer.team-identifier'], self.team)

    def test_wildcards_cannot_cross_team_boundary(self):
        for pattern in ['*', 'TESTTEAM*', '*.test.app', 'TESTTEAM01.*.*']:
            self.assertFalse(keychain.allows(pattern, self.team + '.' + self.bundle))
        self.assertFalse(keychain.allows('TESTTEAM01.*', 'TESTTEAM010.test.app'))

    def test_missing_or_ambiguous_app_prefix_rejected(self):
        for value in [[], ['TESTTEAM01', 'TESTTEAM01'], ['bad-prefix']]:
            self.profile['ApplicationIdentifierPrefix'] = value
            with self.assertRaises(ValueError):
                self.derive(self.profile)


if __name__ == '__main__':
    unittest.main()
