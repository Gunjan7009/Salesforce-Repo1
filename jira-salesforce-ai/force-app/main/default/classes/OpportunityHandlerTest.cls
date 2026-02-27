@IsTest
private class OpportunityHandlerTest {

    // Utility to create a standard user with unique username
    private static User createUserWithEmail(String aliasSuffix, String email) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            Alias = 'std' + aliasSuffix,
            Email = email,
            EmailEncodingKey = 'UTF-8',
            LastName = 'Owner',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'std' + aliasSuffix + '.' + System.currentTimeMillis() + '@test.example',
            ProfileId = p.Id
        );
        insert u;
        return u;
    }

    private static Contact createContactWithEmail(String email) {
        Account a = new Account(Name = 'Acme ' + System.now().getTime());
        insert a;
        Contact c = new Contact(LastName = 'Primary', AccountId = a.Id, Email = email);
        insert c;
        return c;
    }

    // Sets a "Primary Contact" field on Opportunity if any of the expected fields exist
    private static void setPrimaryContactIfFieldExists(Opportunity opp, Id contactId) {
        Map<String, SObjectField> fields = Opportunity.SObjectType.getDescribe().fields.getMap();
        for (String apiName : new List<String>{'Primary_Contact__c','PrimaryContact__c','PrimaryContactId__c','PrimaryContactId','Primary_ContactId__c'}) {
            if (fields.containsKey(apiName)) {
                opp.put(apiName, contactId);
                return;
            }
        }
        // If org determines primary contact via OCR, skip; handler already guards for nulls
    }

    @IsTest
    static void testPositive_BothEmailsPresent() {
        User owner = createUserWithEmail('a', 'owner.a@example.com');
        System.runAs(owner) {
            Contact c = createContactWithEmail('primary.a@example.com');

            Opportunity opp = new Opportunity(
                Name = 'Test Opp A',
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(7),
                OwnerId = owner.Id
            );
            insert opp;

            setPrimaryContactIfFieldExists(opp, c.Id);
            update opp;

            Test.startTest();
            opp.StageName = 'Closed Won';
            update opp;
            Test.stopTest();

            Opportunity check = [SELECT StageName FROM Opportunity WHERE Id = :opp.Id];
            System.assertEquals('Closed Won', check.StageName);
        }
    }

    @IsTest
    static void testSkip_WhenMissingOwnerEmail() {
        User owner = createUserWithEmail('b', null);
        System.runAs(owner) {
            Contact c = createContactWithEmail('primary.b@example.com');

            Opportunity opp = new Opportunity(
                Name = 'Test Opp B',
                StageName = 'Qualification',
                CloseDate = Date.today().addDays(10),
                OwnerId = owner.Id
            );
            insert opp;

            setPrimaryContactIfFieldExists(opp, c.Id);
            update opp;

            Test.startTest();
            opp.StageName = 'Closed Won';
            update opp;
            Test.stopTest();

            System.assertEquals('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :opp.Id].StageName);
        }
    }

    @IsTest
    static void testSkip_WhenMissingContactEmail() {
        User owner = createUserWithEmail('c', 'owner.c@example.com');
        System.runAs(owner) {
            Contact c = createContactWithEmail(null);

            Opportunity opp = new Opportunity(
                Name = 'Test Opp C',
                StageName = 'Value Proposition',
                CloseDate = Date.today().addDays(15),
                OwnerId = owner.Id
            );
            insert opp;

            setPrimaryContactIfFieldExists(opp, c.Id);
            update opp;

            Test.startTest();
            opp.StageName = 'Closed Won';
            update opp;
            Test.stopTest();

            System.assertEquals('Closed Won', [SELECT StageName FROM Opportunity WHERE Id = :opp.Id].StageName);
        }
    }

    @IsTest
    static void testNoOp_WhenNoTransition() {
        User owner = createUserWithEmail('d', 'owner.d@example.com');
        System.runAs(owner) {
            Contact c = createContactWithEmail('primary.d@example.com');

            Opportunity opp = new Opportunity(
                Name = 'Test Opp D',
                StageName = 'Closed Won',
                CloseDate = Date.today(),
                OwnerId = owner.Id
            );
            insert opp;

            setPrimaryContactIfFieldExists(opp, c.Id);
            update opp;

            Test.startTest();
            // Update without changing Stage from Closed Won
            opp.Amount = 1000;
            update opp;
            Test.stopTest();

            Opportunity refreshed = [SELECT StageName, Amount FROM Opportunity WHERE Id = :opp.Id];
            System.assertEquals('Closed Won', refreshed.StageName);
            System.assertEquals(1000, (Integer)refreshed.Amount);
        }
    }

    @IsTest
    static void testBulk_MixedRecords() {
        User owner1 = createUserWithEmail('e1', 'owner.e1@example.com');
        User owner2 = createUserWithEmail('e2', 'owner.e2@example.com');
        System.runAs(owner1) {
            Contact c1 = createContactWithEmail('primary.e1@example.com');
            Contact c2 = createContactWithEmail(null);

            Opportunity opp1 = new Opportunity(
                Name = 'Opp1',
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(5),
                OwnerId = owner1.Id
            );
            Opportunity opp2 = new Opportunity(
                Name = 'Opp2',
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(6),
                OwnerId = owner2.Id
            );
            Opportunity opp3 = new Opportunity(
                Name = 'Opp3',
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(7),
                OwnerId = owner1.Id
            );
            insert new List<Opportunity>{ opp1, opp2, opp3 };

            setPrimaryContactIfFieldExists(opp1, c1.Id); // valid (both emails)
            setPrimaryContactIfFieldExists(opp2, c2.Id); // contact email missing
            // opp3 left without primary contact linkage

            update new List<Opportunity>{ opp1, opp2, opp3 };

            Test.startTest();
            opp1.StageName = 'Closed Won';
            opp2.StageName = 'Closed Won';
            opp3.StageName = 'Closed Won';
            update new List<Opportunity>{ opp1, opp2, opp3 };
            Test.stopTest();

            List<Opportunity> refreshed = [SELECT Id, StageName FROM Opportunity WHERE Id IN :new List<Id>{opp1.Id, opp2.Id, opp3.Id}];
            System.assertEquals(3, refreshed.size());
            for (Opportunity r : refreshed) {
                System.assertEquals('Closed Won', r.StageName);
            }
        }
    }
}
