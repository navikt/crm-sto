public with sharing class stoThreadView {
    @AuraEnabled
    public static ViewData getThreadView(String recordId) {
        Id threadId = validatedId(recordId);
        User viewer = stoPersonContext.currentUser();
        if (viewer.AccountId != null) {
            ThreadReader reader = new ThreadReader();
            Thread__c ownThread = reader.find(threadId, viewer.AccountId);
            if (ownThread != null) {
                authorizeAccount(viewer.AccountId);
                return reader.toViewData(ownThread, viewer.AccountId);
            }
        }
        Id accountId = authorize(threadId);
        Boolean represented = viewer.IsPortalEnabled && accountId != viewer.AccountId;
        return represented
            ? new RepresentedThreadReader().read(threadId, accountId)
            : new ThreadReader().read(threadId, accountId);
    }

    @AuraEnabled
    public static void markAsRead(String recordId) {
        Id threadId = validatedId(recordId);
        Id accountId = authorize(threadId);
        User viewer = stoPersonContext.currentUser();
        Boolean represented = viewer.IsPortalEnabled && accountId != viewer.AccountId;
        if (represented) {
            new RepresentedThreadReader().markAsRead(threadId, accountId);
        } else {
            new ThreadReader().markAsRead(threadId, accountId);
        }
    }

    @AuraEnabled
    public static Boolean createThreadMessage(String recordId, String messageText) {
        Id threadId = validatedId(recordId);
        Id accountId = authorize(threadId);
        User viewer = stoPersonContext.currentUser();
        Message__c message = new Message__c(
            CRM_Thread__c = threadId,
            CRM_Message_Text__c = messageText,
            CRM_From_Contact__c = viewer.ContactId,
            CRM_Read__c = true,
            CRM_Read_Datetime__c = System.now()
        );
        Boolean represented = viewer.IsPortalEnabled && accountId != viewer.AccountId;
        return represented
            ? new RepresentedThreadReader().reply(threadId, accountId, message)
            : new ThreadReader().reply(threadId, accountId, message);
    }

    private static Id validatedId(String recordId) {
        if (String.isBlank(recordId)) {
            throw stoHelperClass.handledError('A valid thread ID is required.');
        }
        Id threadId;
        try {
            threadId = Id.valueOf(recordId);
        } catch (StringException error) {
            throw stoHelperClass.handledError('A valid thread ID is required.');
        }
        if (threadId == null || threadId.getSObjectType() != Thread__c.SObjectType) {
            throw stoHelperClass.handledError('A valid thread ID is required.');
        }
        return threadId;
    }

    private static Id authorize(Id threadId) {
        return authorizeAccount(new RepresentedThreadReader().ownerAccountId(threadId));
    }

    private static Id authorizeAccount(Id ownerAccountId) {
        User viewer = stoPersonContext.currentUser();
        if (!viewer.IsPortalEnabled && viewer.UserType != 'Guest') {
            return ownerAccountId;
        }
        if (ownerAccountId == null) {
            throw unavailable();
        }
        try {
            stoPersonContext.resolveAccountId(ownerAccountId);
        } catch (AuraHandledException error) {
            throw unavailable();
        } catch (stoHelperClass.NoParentalResponsibilityException error) {
            throw unavailable();
        } catch (stoHelperClass.ChildAccountNotFoundException error) {
            throw unavailable();
        }
        return ownerAccountId;
    }

    private static AuraHandledException unavailable() {
        return stoHelperClass.handledError('Thread not found or unavailable.');
    }

    public class ViewData {
        @AuraEnabled
        public Thread__c thread;
        @AuraEnabled
        public List<CRM_MessageHelperExperience.MessageGroupWrapper> messageGroups;
        @AuraEnabled
        public stoReplyContext replyContext;
    }

    private without sharing class RepresentedThreadReader {
        public Id ownerAccountId(Id threadId) {
            List<Thread__c> threads = [
                SELECT CRM_Account__c
                FROM Thread__c
                WHERE Id = :threadId
                WITH SYSTEM_MODE
            ];
            return threads.isEmpty() ? null : threads[0].CRM_Account__c;
        }

        public ViewData read(Id threadId, Id accountId) {
            return new ThreadReader().read(threadId, accountId);
        }

        public void markAsRead(Id threadId, Id accountId) {
            new ThreadReader().markAsRead(threadId, accountId);
        }

        public Boolean reply(Id threadId, Id accountId, Message__c message) {
            return new ThreadReader().reply(threadId, accountId, message);
        }
    }

    private inherited sharing class ThreadReader {
        public ViewData read(Id threadId, Id accountId) {
            Thread__c thread = find(threadId, accountId);
            if (thread == null) {
                throw unavailable();
            }
            return toViewData(thread, accountId);
        }

        public Thread__c find(Id threadId, Id accountId) {
            List<Thread__c> threads = [
                SELECT
                    Id,
                    CRM_Thread_Type__c,
                    CRM_Type__c,
                    STO_ExternalName__c,
                    NKS_Inbox_Title__c,
                    NKS_Inbox_Theme__c,
                    CRM_Is_Closed__c,
                    CRM_Related_Object__c,
                    STO_Category__c,
                    CRM_Contact__c,
                    CRM_Contact__r.Name,
                    CRM_Account__c,
                    CreatedBy.ContactId,
                    (
                        SELECT CRM_From_Contact__c, CRM_From_Contact__r.Name
                        FROM Messages__r
                        WHERE
                            CRM_Type__c = 'Message'
                            AND (CRM_External_Message__c = TRUE
                            OR CRM_From_Contact__c != NULL)
                        ORDER BY CRM_Sent_date__c ASC, CreatedDate ASC, Id ASC
                        LIMIT 1
                    )
                FROM Thread__c
                WHERE Id = :threadId AND CRM_Account__c = :accountId
                WITH SYSTEM_MODE
            ];
            return threads.isEmpty() ? null : threads[0];
        }

        public ViewData toViewData(Thread__c thread, Id accountId) {
            Id threadId = thread.Id;
            ViewData result = new ViewData();
            result.thread = thread;
            if (thread.CRM_Account__c != accountId) {
                throw unavailable();
            }
            result.replyContext = stoReplyContext.fromThread(thread);
            result.messageGroups = groupMessages(
                [
                    SELECT
                        Id,
                        CRM_Message_Text__c,
                        CRM_Type__c,
                        CRM_Event_Type__c,
                        CRM_Sent_date__c,
                        CRM_From_User__c,
                        CRM_From_Contact__c,
                        CRM_From_First_Name__c,
                        CRM_External_Message__c,
                        CRM_From_Label__c,
                        CRM_Sensitive_Information__c
                    FROM Message__c
                    WHERE
                        CRM_Thread__c = :threadId
                        AND CRM_Thread__r.CRM_Account__c = :accountId
                        AND CRM_Event_Type__c != 'JOURNAL'
                    WITH SYSTEM_MODE
                    ORDER BY CRM_Sent_date__c ASC
                ]
            );
            return result;
        }

        public Boolean reply(Id threadId, Id accountId, Message__c message) {
            List<Thread__c> threads = [
                SELECT CRM_isActive__c
                FROM Thread__c
                WHERE Id = :threadId AND CRM_Account__c = :accountId
                WITH SYSTEM_MODE
            ];
            if (threads.isEmpty()) {
                throw unavailable();
            }
            if (!threads[0].CRM_isActive__c) {
                return false;
            }
            try {
                // The Message__c trigger still only lets the person who started the conversation write.
                insert as system message;
                return true;
            } catch (DmlException error) {
                stoHelperClass.logError('Unable to create thread message: ' + error.getDmlType(0));
                throw stoHelperClass.handledError(error.getDmlMessage(0));
            }
        }

        public void markAsRead(Id threadId, Id accountId) {
            List<Message__c> messages = [
                SELECT Id, CRM_Read__c, CRM_Read_Datetime__c
                FROM Message__c
                WHERE CRM_Thread__c = :threadId AND CRM_Thread__r.CRM_Account__c = :accountId AND CRM_Read__c = FALSE
                WITH SYSTEM_MODE
            ];
            for (Message__c message : messages) {
                message.CRM_Read__c = true;
                message.CRM_Read_Datetime__c = System.now();
            }
            try {
                update as system messages;
            } catch (DmlException error) {
                stoHelperClass.logError('Unable to mark thread messages as read: ' + error.getDmlType(0));
                throw stoHelperClass.handledError('Unable to mark thread messages as read.');
            }
        }
    }

    private static List<CRM_MessageHelperExperience.MessageGroupWrapper> groupMessages(List<Message__c> messages) {
        List<CRM_MessageHelperExperience.MessageGroupWrapper> groups = new List<CRM_MessageHelperExperience.MessageGroupWrapper>();
        CRM_MessageHelperExperience.MessageGroupWrapper current;
        Datetime headerTime;
        for (Message__c message : messages) {
            if (message.CRM_Message_Text__c == null) {
                continue;
            }
            if (message.CRM_Type__c == 'Event') {
                CRM_MessageHelperExperience.MessageGroupWrapper event = new CRM_MessageHelperExperience.MessageGroupWrapper(
                    'event'
                );
                event.blockId = 'event_' + message.Id;
                event.eventMessage = message;
                event.eventIsExternal = message.CRM_External_Message__c;
                groups.add(event);
                current = null;
                headerTime = null;
                continue;
            }
            Boolean showHeader = current == null || current.groupIsExternal != message.CRM_External_Message__c;
            if (showHeader) {
                current = new CRM_MessageHelperExperience.MessageGroupWrapper('group');
                current.blockId = 'group_' + message.Id;
                current.groupIsExternal = message.CRM_External_Message__c;
                current.groupMessages = new List<CRM_MessageHelperExperience.Message>();
                groups.add(current);
            } else if (headerTime != null && message.CRM_Sent_date__c != null) {
                showHeader = message.CRM_Sent_date__c.getTime() - headerTime.getTime() >= 3600000;
            }
            current.groupMessages.add(new CRM_MessageHelperExperience.Message(message, showHeader));
            if (showHeader) {
                headerTime = message.CRM_Sent_date__c;
            }
        }
        return groups;
    }
}
