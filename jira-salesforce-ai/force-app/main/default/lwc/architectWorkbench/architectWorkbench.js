import { LightningElement, api, track } from 'lwc';
import getRequirement from '@salesforce/apex/JiraRequirementController.getRequirement';
import approveDesign from '@salesforce/apex/JiraRequirementController.approveDesign';
// FIX 1: Import the correct method name 'askTA'
import askTA from '@salesforce/apex/OpenAIService.askTA'; 
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';

export default class ArchitectWorkbench extends LightningElement {
    @api recordId;
    @track record;
    @track taPrompt = '';
    @track aiResponse = ''; 
    @track loading = false;
    @track error;
    @track showFullDescription = false;

    connectedCallback() { this.loadRecord(); }

    get isLocked() { return !this.record || this.record.BA_Status__c !== 'Approved'; }
    get descriptionToggleLabel() { return this.showFullDescription ? 'Less' : 'More'; }

    loadRecord() {
        this.loading = true;
        getRequirement({ recordId: this.recordId })
            .then(res => {
                this.record = res;
                this.taPrompt = ''; 
                this.aiResponse = res.Technical_Solution__c || '';
                this.loading = false;
            })
            .catch(err => {
                this.loading = false;
                this.error = JSON.stringify(err);
            });
    }

    toggleDescription() { this.showFullDescription = !this.showFullDescription; }
    handlePromptChange(evt) { this.taPrompt = evt.target.value; }
    handleResponseChange(evt) { this.aiResponse = evt.target.value; }

    async handleAskAI() {
        if (!this.taPrompt) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Validation', message: 'Please enter an instruction for the AI.', variant: 'warning' }));
            return;
        }
        
        this.loading = true;
        try {
            // FIX 2: Call the new method 'askTA'
            const answer = await askTA({ jiraReqId: this.recordId, taPrompt: this.taPrompt });
            this.aiResponse = answer || '';
        } catch (err) {
            this.error = JSON.stringify(err);
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message: 'AI Request Failed. Check Debug Logs.', variant: 'error' }));
        } finally {
            this.loading = false;
        }
    }

    async handleApprove() {
        if (!this.aiResponse) {
             this.dispatchEvent(new ShowToastEvent({ title: 'Validation', message: 'Solution box is empty.', variant: 'error' }));
             return;
        }
        if (!confirm('Approve Technical Solution?')) return;
        
        this.loading = true;
        try {
            const res = await approveDesign({ recordId: this.recordId, prompt: this.taPrompt, response: this.aiResponse });
            this.record = res;
            getRecordNotifyChange([{recordId: this.recordId}]);
            this.dispatchEvent(new ShowToastEvent({ title: 'Success', message: 'Technical Solution Approved.', variant: 'success' }));
        } catch (err) {
            this.error = JSON.stringify(err);
        } finally {
            this.loading = false;
        }
    }
}