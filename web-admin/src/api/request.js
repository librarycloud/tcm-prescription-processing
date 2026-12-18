import axios from 'axios';
import { clearAppStorage } from '@/utils/storage';
import { getToken } from '@/utils/token';
import { useUserStore } from '@/stores/user';
import router from '@/router';

const service = axios.create({
  baseURL: import.meta.env.VITE_API_BASE_URL || '/api',
  timeout: 15000
});

// 防止多个并发请求同时 401 时重复弹窗和跳转
let isRedirectingToLogin = false;

service.interceptors.request.use((config) => {
  const token = getToken();
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
});

service.interceptors.response.use(
  (response) => {
    if (response.config.responseType === 'blob') return response.data;
    const body = response.data;

    if (body && typeof body === 'object' && 'code' in body) {
      if (body.code === 0) return body.data;
      const message = body.message || '请求失败';
      ElMessage.error(message);
      const err = new Error(message);
      err.reportedByInterceptor = true;
      return Promise.reject(err);
    }

    const message = '接口返回格式异常，请检查后端地址或 /api 代理配置';
    ElMessage.error(message);
    const err = new Error(message);
    err.reportedByInterceptor = true;
    return Promise.reject(err);
  },
  async (error) => {
    const status = error.response?.status;
    let payloadMessage = error.response?.data?.message;
    if (!payloadMessage && error.response?.data instanceof Blob) {
      try {
        const text = await error.response.data.text();
        const parsed = JSON.parse(text);
        if (parsed?.message) payloadMessage = parsed.message;
      } catch {
        // Non-JSON blob error body
      }
    }
    const message = payloadMessage || error.message || '网络异常，请稍后重试';

    
    if (status === 401) {
      // 如果是登录接口自身的 401，直接抛出后端原本的提示（如：账号密码错误），不触发全局的过期弹窗
      if (error.config && error.config.url && error.config.url.includes('/login')) {
        ElMessage.error(message);
        const err = new Error(message);
        err.reportedByInterceptor = true;
        return Promise.reject(err);
      }

      if (!isRedirectingToLogin) {
        isRedirectingToLogin = true;
        try {
          useUserStore().clearAuth();
        } catch {
          clearAppStorage();
        }
        ElMessage.error('登录已过期，请重新登录');
        // 保留当前页面路径，重新登录后可跳回
        const currentPath = router.currentRoute?.value?.fullPath;
        const redirect =
          currentPath && !currentPath.startsWith('/login') ? currentPath : undefined;
        router.replace({ path: '/login', query: redirect ? { redirect } : undefined });
        setTimeout(() => {
          isRedirectingToLogin = false;
        }, 2000);
      }
      error.reportedByInterceptor = true;
      return Promise.reject(error);
    }

    ElMessage.error(message);
    const err = new Error(message);
    err.reportedByInterceptor = true;
    return Promise.reject(err);
  }
);

export default service;

