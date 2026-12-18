import { request } from '../utils/request';
import { getDeviceLabel } from '../utils/wechat';

export function login(data) {
  return request({
    url: '/auth/login',
    method: 'POST',
    data: { deviceName: getDeviceLabel(), ...(data || {}) }
  });
}

export function userLogin(data) {
  return request({
    url: '/auth/user-login',
    method: 'POST',
    data: { deviceName: getDeviceLabel(), ...(data || {}) }
  });
}

export function wechatLogin(code) {
  return request({
    url: '/auth/wechat-login',
    method: 'POST',
    data: { code, deviceName: getDeviceLabel() }
  });
}

export function bindWechat(code) {
  return request({
    url: '/auth/wechat-bind',
    method: 'POST',
    data: { code }
  });
}

export function rebindWechat(data) {
  return request({
    url: '/auth/wechat-rebind',
    method: 'POST',
    data
  });
}

export function bindWechatByPickupCode(data) {
  return request({
    url: '/auth/wechat-bind-pickup',
    method: 'POST',
    data: { deviceName: getDeviceLabel(), ...(data || {}) }
  });
}

export function getWechatStatus() {
  return request({ url: '/auth/wechat-status' });
}

export function unbindWechat(password) {
  return request({
    url: '/auth/wechat-unbind',
    method: 'POST',
    data: { password }
  });
}

export function logout() {
  return request({
    url: '/auth/logout',
    method: 'POST'
  });
}

export function getSessions() {
  return request({
    url: '/auth/sessions',
    forceRefresh: true
  });
}

export function revokeSession(jti) {
  return request({
    url: `/auth/sessions/${encodeURIComponent(jti)}`,
    method: 'DELETE'
  });
}

export function getLegalDocs() {
  return request({
    url: '/app/legal-docs'
  });
}
