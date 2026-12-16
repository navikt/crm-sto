public without sharing class STO_ThreadPolicy {
    public static final Integer MAX_THREAD_COUNT_STO = 3;
    public static final Integer MAX_THREAD_COUNT_BTO = 10;
    public static final Integer MAX_MESSAGE_LENGTH = 2000;

    public static Boolean allowsRepresentation(String threadType, String category, String inboxTheme) {
        throw unavailable();
    }

    public static void validateRepresentation(String threadType, String category, String inboxTheme) {
        throw unavailable();
    }

    public static String creationType(String threadType) {
        throw unavailable();
    }

    public static List<String> getThreadTypes(String threadType) {
        throw unavailable();
    }

    public static Integer maxThreadCount(String threadType) {
        throw unavailable();
    }

    public static String validateCategory(String category) {
        throw unavailable();
    }

    public static void lockAccount(Id accountId) {
        throw unavailable();
    }

    public static Integer countOpenThreads(Id accountId, String category, String threadType) {
        throw unavailable();
    }

    public static Boolean hasCategoryAtLimit(Id accountId) {
        throw unavailable();
    }

    private static AuraHandledException unavailable() {
        return new AuraHandledException('The feature-branch thread policy is unavailable during the SIT2 rollback.');
    }
}
