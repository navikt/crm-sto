public with sharing class relatedConversationNoteHelper {
    @AuraEnabled(cacheable=true)
    public static List<Conversation_Note__c> getRelatedConversations(
        String behandlingskjede,
        String behandlingsId,
        String apiRef
    ) {
        return new RelatedNotes().find(behandlingskjede, behandlingsId, apiRef, null);
    }

    public inherited sharing class RelatedNotes {
        public List<Conversation_Note__c> find(
            String behandlingskjede,
            String behandlingsId,
            String apiRef,
            Set<Id> accountIds
        ) {
            if (behandlingskjede == null || (behandlingsId == null && apiRef == null)) {
                return null;
            }
            String condition;
            if (behandlingskjede == behandlingsId || behandlingskjede == apiRef) {
                condition =
                    'CRM_Henvendelse_BehandlingskjedeId__c = :behandlingskjede ' +
                    'AND ((CRM_Henvendelse_BehandlingsId__c != :behandlingsId ' +
                    'AND CRM_Henvendelse_BehandlingsId__c != NULL) ' +
                    'OR (CRM_API_Reference__c != :apiRef AND CRM_API_Reference__c != NULL))';
            } else {
                condition =
                    '(CRM_Henvendelse_BehandlingsId__c = :behandlingskjede ' +
                    'OR CRM_API_Reference__c = :behandlingskjede)';
            }
            if (accountIds != null) {
                condition += ' AND CRM_Account__c IN :accountIds';
            }
            return Database.query(
                'SELECT Id, CRM_Date_Time_Registered__c FROM Conversation_Note__c WHERE ' +
                    condition +
                    ' ORDER BY CRM_Date_Time_Registered__c DESC'
            );
        }
    }
}
