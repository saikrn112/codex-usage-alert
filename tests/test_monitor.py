import unittest
from codex_alert import classify, transition

class MonitorTests(unittest.TestCase):
    def test_recovery(self):
        a = classify({"accountId":"a","ordinaryUsageAllowed":False})
        b = classify({"accountId":"a","ordinaryUsageAllowed":True})
        self.assertTrue(transition(a,b))
        self.assertFalse(transition(b,b))
        self.assertFalse(transition(None,b))

    def test_unknown(self):
        for data in ({}, {"accountId":"a","ordinaryUsageAllowed":None},
                     {"ordinaryUsageAllowed":True},
                     {"accountId":"a","ordinaryUsageAllowed":1}):
            self.assertIsNone(classify(data))

    def test_account_change(self):
        self.assertFalse(transition(
            classify({"accountId":"a","ordinaryUsageAllowed":False}),
            classify({"accountId":"b","ordinaryUsageAllowed":True})))

    def test_no_recovery(self):
        a = classify({"accountId":"a","ordinaryUsageAllowed":False})
        self.assertFalse(transition(a,a))
        self.assertFalse(transition(a,None))
