export default {
  historyPath: './allure3.jsonl',
  appendHistory: process.env.ALLURE_APPEND_HISTORY === 'true',
  plugins: {
    awesome: {
      options: {
        groupBy: ['parentSuite', 'suite', 'subSuite'],
      },
    },
  },
};
