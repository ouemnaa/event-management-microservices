module.exports = { '/api/**': { target: process.env.GATEWAY_URL || 'http://127.0.0.1:18080', secure: false, changeOrigin: true, pathRewrite: { '^/api': '' } } };
