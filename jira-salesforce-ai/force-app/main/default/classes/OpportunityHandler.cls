public with sharing class OpportunityHandler {

    public static void handleAfterUpdate(List<Opportunity> newList, Map<Id, Opportunity> oldMap) {
        if (newList == null || newList.isEmpty()) return;

        // Identify Opps that transitioned to Closed Won
        List<Opportunity> transitioned = new List<Opportunity>();
        for (Opportunity opp : newList) {
            Opportunity oldOpp = oldMap != null ? oldMap.get(opp.Id) : null;
            if (oldOpp == null) continue;

            if (opp.StageName == 'Closed Won' && oldOpp.StageName != 'Closed Won') {
                transitioned.add(opp);
            }
        }
        if (transitioned.isEmpty()) return;

        // Collect OwnerIds and Primary Contact Ids
        Set<Id> ownerIds = new Set<Id>();
        Set<Id> contactIds = new Set<Id>();
        Map<Id, Id> oppIdToPrimaryContactId = new Map<Id, Id>();
        for (Opportunity opp : transitioned) {
            if (opp.OwnerId != null) ownerIds.add(opp.OwnerId);

            Id primaryContactId = getPrimaryContactId(opp);
            if (primaryContactId != null) {
                contactIds.add(primaryContactId);
                oppIdToPrimaryContactId.put(opp.Id, primaryContactId);
            }
        }

        Map<Id, User> ownersById = new Map<Id, User>();
        if (!ownerIds.isEmpty()) {
            for (User u : [
                SELECT Id, Name, Email
                FROM User
                WHERE Id IN :ownerIds
            ]) {
                ownersById.put(u.Id, u);
            }
        }

        Map<Id, Contact> contactsById = new Map<Id, Contact>();
        if (!contactIds.isEmpty()) {
            for (Contact c : [
                SELECT Id, Name, Email
                FROM Contact
                WHERE Id IN :contactIds
            ]) {
                contactsById.put(c.Id, c);
            }
        }

        // Build emails
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        for (Opportunity opp : transitioned) {
            User owner = ownersById.get(opp.OwnerId);
            Id pId = oppIdToPrimaryContactId.get(opp.Id);
            Contact primaryContact = pId != null ? contactsById.get(pId) : null;

            if (owner == null || String.isBlank(owner.Email) || primaryContact == null || String.isBlank(primaryContact.Email)) {
                continue;
            }

            String subject = 'Opportunity Closed Won: ' + (opp.Name == null ? '' : opp.Name);

            String body = ''
                + 'Dear ' + owner.Name + ',\n\n'
                + 'The Opportunity "' + opp.Name + '" has been marked as Closed Won.\n\n'
                + 'Details:\n'
                + '- Amount: ' + (opp.Amount == null ? '' : String.valueOf(opp.Amount)) + '\n'
                + '- Close Date: ' + (opp.CloseDate == null ? '' : opp.CloseDate.format()) + '\n'
                + '- Next Steps: \n\n'
                + 'Thank you,\n'
                + 'Your Company Name';

            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new List<String>{ owner.Email, primaryContact.Email });
            mail.setSubject(subject);
            mail.setPlainTextBody(body);

            emails.add(mail);
        }

        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails, false);
        }
    }

    // Helper to obtain Primary Contact Id for an Opportunity using common API names.
    private static Id getPrimaryContactId(Opportunity opp) {
        Map<String, SObjectField> fields = Opportunity.SObjectType.getDescribe().fields.getMap();
        List<String> candidates = new List<String>{
            'Primary_Contact__c',
            'PrimaryContact__c',
            'PrimaryContactId__c',
            'PrimaryContactId',
            'Primary_ContactId__c'
        };

        for (String apiName : candidates) {
            if (fields.containsKey(apiName)) {
                try {
                    return (Id) opp.get(apiName);
                } catch (Exception e) {
                    // ignore
                }
            }
        }
        return null;
    }
}
