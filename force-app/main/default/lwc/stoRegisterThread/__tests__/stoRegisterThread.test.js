import { createElement } from 'lwc';
import { setImmediate } from 'timers';
import StoRegisterThread from 'c/stoRegisterThread';
import { CurrentPageReference } from 'lightning/navigation';
import getRepresentableChildren from '@salesforce/apex/stoPersonContext.getRepresentableChildren';
import allowsRepresentation from '@salesforce/apex/stoHelperClass.allowsRepresentation';
import getOpenThreads from '@salesforce/apex/stoInboxHelper.getAccessibleOpenThreadsForPerson';
import createThread from '@salesforce/apex/stoHelperClass.createThread';

jest.mock(
    '@salesforce/apex/stoPersonContext.getRepresentableChildren',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/stoHelperClass.allowsRepresentation',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/stoHelperClass.getNewsBasedOnTheme',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/stoHelperClass.getThemes',
    () => ({ default: jest.fn().mockResolvedValue([{ STO_Category__c: 'Familie' }, { STO_Category__c: 'Helse' }]) }),
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/stoInboxHelper.getAccessibleOpenThreadsForPerson',
    () => ({ default: jest.fn().mockResolvedValue([]) }),
    { virtual: true }
);
jest.mock('@salesforce/apex/stoHelperClass.putCloseIntent', () => ({ default: jest.fn().mockResolvedValue() }), {
    virtual: true
});
jest.mock('@salesforce/apex/stoHelperClass.createThread', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/stoHelperClass.closeThread', () => ({ default: jest.fn() }), { virtual: true });
jest.mock(
    'c/inboxAmplitude',
    () => ({
        AnalyticsEvents: {},
        logNavigationEvent: jest.fn(),
        logButtonEvent: jest.fn(),
        getComponentName: jest.fn(),
        logFilterEvent: jest.fn(),
        setDecoratorParams: jest.fn()
    }),
    { virtual: true }
);
jest.mock('c/navUrl', () => ({ resolveNavUrls: (url) => url }), { virtual: true });
jest.mock('@salesforce/community/basePath', () => ({ default: '/s' }), { virtual: true });

const CHILD_ID = '001000000000001AAA';
const CHILD_IDENT = '12345678904';
const children = [{ label: 'Child (8)', value: CHILD_ID, representedPersonIdentifier: CHILD_IDENT }];
const flushPromises = () => new Promise((resolve) => setImmediate(resolve));

async function renderForm(policy = true) {
    const element = createElement('c-sto-register-thread', { is: StoRegisterThread });
    element.threadTypeToMake = 'STO';
    document.body.appendChild(element);
    CurrentPageReference.emit({
        attributes: { name: 'Skriv_til_oss__c' },
        state: { category: 'familie' }
    });
    await flushPromises();
    getRepresentableChildren.emit(children);
    allowsRepresentation.emit(policy);
    await flushPromises();
    return element;
}

describe('server-authorized registration', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('uses server eligibility and waits for a confirmed child before querying', async () => {
        const element = await renderForm();
        expect(getOpenThreads).not.toHaveBeenCalled();
        expect(allowsRepresentation.getLastConfig()).toEqual({
            threadType: 'STO',
            category: 'familie',
            inboxTheme: 'Familie og barn'
        });
        const selection = element.shadowRoot.querySelector('c-ds-combobox');
        expect(selection.options[1]).toEqual(children[0]);
        selection.dispatchEvent(new CustomEvent('selectionchange', { detail: { value: CHILD_ID } }));
        element.shadowRoot.querySelector('.person-selection-panel + button').click();
        await flushPromises();
        expect(getOpenThreads).toHaveBeenCalledWith({
            category: 'familie',
            threadType: 'STO',
            representedAccountId: CHILD_ID
        });
        expect(element.shadowRoot.querySelector('.represented-person-banner')).not.toBeNull();
    });

    it('keeps self lookup when the server disallows representation', async () => {
        const element = await renderForm(false);
        expect(element.shadowRoot.querySelector('c-ds-combobox')).toBeNull();
        expect(getOpenThreads).toHaveBeenCalledWith({
            category: 'familie',
            threadType: 'STO',
            representedAccountId: null
        });
    });

    it('submits the verified child identifier while retaining the actor as implicit sender', async () => {
        const open = jest.spyOn(window, 'open').mockImplementation(() => {});
        const scroll = jest.spyOn(window, 'scrollTo').mockImplementation(() => {});
        try {
            createThread.mockResolvedValueOnce({ Id: 'a00000000000001AAA', Name: 'Skriv til oss' });
            const element = await renderForm();
            element.shadowRoot
                .querySelector('c-ds-combobox')
                .dispatchEvent(new CustomEvent('selectionchange', { detail: { value: CHILD_ID } }));
            element.shadowRoot.querySelector('.person-selection-panel + button').click();
            await flushPromises();
            element.shadowRoot
                .querySelector('c-ds-textarea')
                .dispatchEvent(new CustomEvent('textchanged', { detail: 'Message for the child' }));
            element.shadowRoot.querySelector('c-ds-radio').value = true;
            element.shadowRoot
                .querySelector('c-ds-checkbox')
                .dispatchEvent(new CustomEvent('checkedchanged', { detail: true }));
            element.shadowRoot.querySelector('button[type="submit"]').click();
            await flushPromises();
            expect(createThread).toHaveBeenCalledWith({
                info: {
                    theme: 'familie',
                    msgText: 'Message for the child',
                    medskriv: true,
                    type: 'STO',
                    inboxTitle: 'Skriv til oss',
                    inboxTheme: 'Familie og barn',
                    disabilityCampaign: false,
                    representedPersonIdentifier: CHILD_IDENT
                }
            });
        } finally {
            open.mockRestore();
            scroll.mockRestore();
        }
    });

    it.each(['fails', 'removes the child', 'revokes eligibility'])(
        'does not convert a child to self when lookup %s',
        async (change) => {
            const consoleError = jest.spyOn(console, 'error').mockImplementation(() => {});
            try {
                const element = await renderForm();
                element.shadowRoot
                    .querySelector('c-ds-combobox')
                    .dispatchEvent(new CustomEvent('selectionchange', { detail: { value: CHILD_ID } }));
                element.shadowRoot.querySelector('.person-selection-panel + button').click();
                await flushPromises();
                getOpenThreads.mockClear();
                if (change === 'fails') {
                    getRepresentableChildren.error();
                } else if (change === 'removes the child') {
                    getRepresentableChildren.emit([]);
                } else {
                    allowsRepresentation.emit(false);
                }
                await flushPromises();
                expect(getOpenThreads).not.toHaveBeenCalled();
                expect(element.shadowRoot.querySelector('.load-error')).not.toBeNull();
                expect(element.shadowRoot.querySelector('c-ds-textarea')).toBeNull();
            } finally {
                consoleError.mockRestore();
            }
        }
    );
});
