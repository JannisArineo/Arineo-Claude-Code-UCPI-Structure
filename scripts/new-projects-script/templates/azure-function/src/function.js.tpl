const { app } = require('@azure/functions');

app.http('{{WORKLOAD}}', {
    methods: ['GET', 'POST'],
    authLevel: 'anonymous',
    handler: async (request, context) => {
        context.log('{{PROJECT_NAME}} triggered');
        return { body: 'OK' };
    }
});
