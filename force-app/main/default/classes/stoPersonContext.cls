public with sharing class stoPersonContext {
    @TestVisible
    private static Map<Id, User> viewersById = new Map<Id, User>();

    public static User currentUser() {
        throw unavailable();
    }

    public static AccountIdentity getCurrentUserAccountIdentity() {
        throw unavailable();
    }

    public static AccountIdentity resolveThreadAccountIdentity(String representedIdentifier) {
        throw unavailable();
    }

    public static AccountIdentity getRepresentedAccountIdentity(String personIdentifier) {
        throw unavailable();
    }

    @AuraEnabled(cacheable=true)
    public static List<PersonOption> getRepresentableChildren() {
        throw unavailable();
    }

    public static Id resolveAccountId(Id representedAccountId) {
        throw unavailable();
    }

    public static Integer ageInYears(Date birthDate) {
        throw unavailable();
    }

    private static AuraHandledException unavailable() {
        return new AuraHandledException('The feature-branch person context is unavailable during the SIT2 rollback.');
    }

    public class AccountIdentity {
        public Id accountId { get; private set; }
        public Id contactId { get; private set; }
        public String personIdentifier { get; private set; }

        public AccountIdentity(Id accountId, Id contactId, String personIdentifier) {
            this.accountId = accountId;
            this.contactId = contactId;
            this.personIdentifier = personIdentifier;
        }
    }

    public class PersonOption {
        @AuraEnabled
        public String label;
        @AuraEnabled
        public Id value;
        @AuraEnabled
        public String representedPersonIdentifier;

        public PersonOption(Account child) {
            throw unavailable();
        }
    }
}
